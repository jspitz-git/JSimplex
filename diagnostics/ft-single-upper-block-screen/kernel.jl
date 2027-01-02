const NAMES=("span16x4","hint32","block4","unit4","zero4","direct16","direct32","block_sparse","block32")
const ARMS=length(NAMES)
@inline ready_prefix(f,c,o,x)=Main.SingleDiagonalIntegration.ready_prefix(f,c,o,x)
@inline available(f,o)=Main.SingleTailIntegration.available(f,o)

# The uncached path never reads a cached diagonal or span. Use the same
# physical column loop with p=0, including _upper_diagonal for every slot.
@inline function direct_ok(out,x,f,cols,order)
    r=f.row_cache
    x isa Vector{Float64} && x===f.work && out isa Vector{Float64} &&
        !Main.AdaptiveFtran.AUDIT && !Main.AdaptiveStages.WORK &&
        Main.AdaptiveFtran.environment() && !r.upper_dirty && r.upper_prefix_safe &&
        cols===r.active_upper && length(cols)<=length(x) &&
        length(x)==length(f.upper)==length(order.order)==length(f.column_order)==length(out) &&
        !Base.mightalias(out,x)
end

function tail32!(x,upper,cols,order,sparse,p)
    for slot in length(cols):-1:p+1
        if Sys.ARCH===:aarch64 && Sys.WORD_SIZE==64 && slot>p+32
            future=upper[cols[slot-32]]
            Main.PairedUpperLookahead.hint(future.indices.ids)
            Main.PairedUpperLookahead.hint(future.values)
        end
        j=cols[slot]
        col=upper[j]
        id=order.order[j]
        d=Main.JS._upper_diagonal(col,j)
        v=x[id]/d
        x[id]=v
        sparse && iszero(v) && continue
        Main.SingleTailIntegration.scatter4!(x,col,id,v)
    end
    x
end

# Unsigned subtraction wraps both signed zeros above the finite range.
@inline valid(d::Float64)=(reinterpret(UInt64,abs(d))-UInt64(1)) < 0x7fefffffffffffff
@inline signs(x,d)=reinterpret(Float64,reinterpret(UInt64,x) ⊻ (reinterpret(UInt64,d)&0x8000000000000000))
@inline function divide4(a,b,c,e,d1,d2,d3,d4,::Val{K}) where K
    if K==3
        if (abs(d1)==1.0) & (abs(d2)==1.0) & (abs(d3)==1.0) & (abs(d4)==1.0) &
           isfinite(a) & isfinite(b) & isfinite(c) & isfinite(e)
            return signs(a,d1),signs(b,d2),signs(c,d3),signs(e,d4)
        end
    elseif K==4
        if iszero(a) & iszero(b) & iszero(c) & iszero(e)
            return signs(a,d1),signs(b,d2),signs(c,d3),signs(e,d4)
        end
    end
    return a/d1,b/d2,c/d3,e/d4
end

function blocks!(out,x,dest,order,cache,p,spans,kind)
    right=length(x)
    for k in length(spans):-1:1
        s=spans[k]
        left=right-s.count+1
        if left<=p
            stop=min(p,right)
            if stop-left+1>=8
                i=stop-left
                # Bound both contiguous ranges before the grouped accesses.
                if 1<=s.physical<=length(x)-i && 1<=s.destination<=length(out)-i
                    @inbounds while i>=3
                        j=s.physical+i
                        d1,d2,d3,d4=cache[j],cache[j-1],cache[j-2],cache[j-3]
                        # On a bad block resume scalar checks at its first
                        # (highest) column, before any division or store.
                        (valid(d1)&valid(d2)&valid(d3)&valid(d4)) || break
                        a,b,c,e=divide4(x[j],x[j-1],x[j-2],x[j-3],d1,d2,d3,d4,kind)
                        t=s.destination+i
                        x[j]=a;out[t]=a
                        x[j-1]=b;out[t-1]=b
                        x[j-2]=c;out[t-2]=c
                        x[j-3]=e;out[t-3]=e
                        i-=4
                    end
                end
                for offset in i:-1:0
                    id=s.physical+offset
                    d=cache[id]
                    (iszero(d)||!isfinite(d)) && return left+offset
                    v=x[id]/d
                    x[id]=v
                    out[s.destination+offset]=v
                end
            else
                for j in stop:-1:left
                    id=order.order[j]
                    d=cache[id]
                    (iszero(d)||!isfinite(d)) && return j
                    v=x[id]/d
                    x[id]=v
                    out[dest[j]]=v
                end
            end
        end
        right=left-1
    end
    return right
end

function candidate!(out,x,f,cols,order,sparse,::Val{M}) where M
    T=Main.SingleTailIntegration
    S=Main.SingleOutputIntegration
    n=length(x)
    p=ready_prefix(f,cols,order,x)
    if p==0
        if (M==5 || M==6 || (M==7 && sparse)) && direct_ok(out,x,f,cols,order)
            if M==6
                tail32!(x,f.upper,cols,order,sparse,0)
            else
                T.tail!(x,f.upper,cols,order,sparse,0)
            end
        else
            Main.AdaptiveFtran.upper!(x,nothing,f,cols,order,sparse)
        end
        return S.emit!(out,x,f.column_order,order,1,n)
    end
    cache=Main.PairedSingletonCache.CACHE.diagonal
    dest=f.column_order
    if !(out isa Vector{Float64} && length(out)==length(dest)==n) ||
       Base.mightalias(out,x) || Base.mightalias(out,cache)
        return S.reference!(out,x,f,cols,order,sparse)
    end
    if M==1 || M==8
        tail32!(x,f.upper,cols,order,sparse,p)
    else
        T.tail!(x,f.upper,cols,order,sparse,p)
    end
    if available(f,order)
        spans=Main.SpanOutput.META.spans
        if (2<=M<=4) || M==7 || M==8
            todo=blocks!(out,x,dest,order,cache,p,spans,Val(M>=7 ? 2 : M))
        else
            todo=T.prefix_spans!(out,x,dest,order,cache,p,spans)
        end
        if todo>0
            Main.AdaptiveStages.upper_single!(x,f.upper,view(cols,1:todo),order,sparse)
            return S.emit!(out,x,dest,order,1,n)
        end
    else
        for j in p:-1:1
            id=order.order[j]
            d=cache[id]
            if iszero(d) || !isfinite(d)
                Main.AdaptiveStages.upper_single!(x,f.upper,view(cols,1:j),order,sparse)
                return S.emit!(out,x,dest,order,1,n)
            end
            v=x[id]/d
            x[id]=v
            out[dest[j]]=v
        end
    end
    S.emit!(out,x,dest,order,p+1,n)
end
