const NAMES=("prototype","slots","hint8","hint16","hint32","hint16x4","spans","span16","span16x4")
const ARMS=length(NAMES)
@inline ready_prefix(f,c,o,x)=Main.SingleDiagonalIntegration.ready_prefix(f,c,o,x)
@inline function available(f,order)
    meta=Main.SpanOutput.META
    Main.SpanController.WINDOW.enabled && meta.age==length(f.updates) &&
        meta.order.value===order && meta.destination.value===f.column_order && !isempty(meta.spans)
end

@inline function scatter4!(x,col,id,v)
    ids=col.indices.ids
    a=col.values
    last=length(ids)
    if last==0 || ids[last]!=id || length(a)!=last
        return Main.AdaptiveStages.scatter!(x,col,id,v)
    end
    # Match the original scatter bounds and sequential writes, including duplicate targets.
    @inbounds begin
        k=1
        while k+3<last
            i1,i2,i3,i4=ids[k],ids[k+1],ids[k+2],ids[k+3]
            a1,a2,a3,a4=a[k],a[k+1],a[k+2],a[k+3]
            x[i1]-=a1*v
            x[i2]-=a2*v
            x[i3]-=a3*v
            x[i4]-=a4*v
            k+=4
        end
        for t in k:last-1
            x[ids[t]]-=a[t]*v
        end
    end
    nothing
end
function tail!(x,upper,cols,order,sparse,p,::Val{D},::Val{Four}) where {D,Four}
    for slot in length(cols):-1:p+1
        if D>0 && Sys.ARCH===:aarch64 && Sys.WORD_SIZE==64 && slot>p+D
            future=upper[cols[slot-D]]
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
        if Four
            scatter4!(x,col,id,v)
        else
            Main.AdaptiveStages.scatter!(x,col,id,v)
        end
    end
    x
end

# Descend over already published spans. Return the last unprocessed index
# for a scalar restart, without repeating any division.
function prefix_spans!(out,x,dest,order,cache,p,spans)
    right=length(x)
    for k in length(spans):-1:1
        s=spans[k]
        left=right-s.count+1
        if left<=p
            stop=min(p,right)
            if stop-left+1>=8
                for offset in (stop-left):-1:0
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
    S=Main.SingleOutputIntegration
    n=length(x)
    p=ready_prefix(f,cols,order,x)
    if p==0
        Main.AdaptiveFtran.upper!(x,nothing,f,cols,order,sparse)
        return S.emit!(out,x,f.column_order,order,1,n)
    end
    cache=Main.PairedSingletonCache.CACHE.diagonal
    dest=f.column_order
    if !(out isa Vector{Float64} && length(out)==length(dest)==n) ||
       Base.mightalias(out,x) || Base.mightalias(out,cache)
        return S.reference!(out,x,f,cols,order,sparse)
    end
    if M==6
        Main.AdaptiveStages.upper_single!(x,f.upper,view(cols,p+1:length(cols)),order,sparse)
    else
        distance=M==1 ? 0 : M==2 ? 8 : M==4 ? 32 : 16
        tail!(x,f.upper,cols,order,sparse,p,Val(distance),Val(M==5 || M==8))
    end
    if M>=6 && available(f,order)
        todo=prefix_spans!(out,x,dest,order,cache,p,Main.SpanOutput.META.spans)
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
