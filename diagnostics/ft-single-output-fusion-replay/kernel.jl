@inline ready_prefix(f,cols,order,x)=Main.SingleDiagonalIntegration.ready_prefix(f,cols,order,x)
@inline function emit!(out,x,dest,order,first,n)
    for j in first:n
        out[dest[j]]=x[order.order[j]]
    end
    out
end
function reference!(out,x,f,cols,order,sparse)
    Main.SingleDiagonalIntegration.solve!(x,f,cols,order,sparse)
    emit!(out,x,f.column_order,order,1,length(x))
end

function candidate!(out,x,f,cols,order,sparse)
    n=length(x)
    p=ready_prefix(f,cols,order,x)
    if p==0
        Main.AdaptiveFtran.upper!(x,nothing,f,cols,order,sparse)
        return emit!(out,x,f.column_order,order,1,n)
    end
    cache=Main.PairedSingletonCache.CACHE.diagonal
    dest=f.column_order
    if !(out isa Vector{Float64} && length(out)==length(dest)==n) ||
       Base.mightalias(out,x) || Base.mightalias(out,cache)
        return reference!(out,x,f,cols,order,sparse)
    end
    Main.AdaptiveStages.upper_single!(x,f.upper,view(cols,p+1:length(cols)),order,sparse)
    # column_order is a permutation. Preserve the order of every division.
    for j in p:-1:1
        id=order.order[j]
        d=cache[id]
        if iszero(d) || !isfinite(d)
            Main.AdaptiveStages.upper_single!(x,f.upper,view(cols,1:j),order,sparse)
            return emit!(out,x,dest,order,1,n)
        end
        v=x[id]/d
        x[id]=v
        out[dest[j]]=v
    end
    emit!(out,x,dest,order,p+1,n)
end
