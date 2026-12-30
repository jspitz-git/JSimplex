# Read-only use of the certified singleton prefix. No build or publication.
@inline function ready_prefix(f,columns,order,x)
    K=Main.PairedSingletonCache
    c=K.CACHE
    rows=f.row_cache
    n=length(f.upper)
    if x isa Vector{Float64} && x===f.work &&
       !Main.AdaptiveFtran.AUDIT && !Main.AdaptiveStages.WORK &&
       Main.AdaptiveFtran.environment() &&
       rows.upper_prefix_safe && !rows.upper_dirty && columns===rows.active_upper &&
       length(columns)==length(order.order)==length(x)==length(c.diagonal)==n &&
       c.valid && !c.pending && c.age==length(f.updates) && K.owns(c,f,order) &&
       x!==c.diagonal && !Base.mightalias(x,c.diagonal)
        p=Main.PairedUpperFusion.PREFIX[]
        0<p<=n && return p
    end
    return 0
end

function candidate!(x,f,columns,order,sparse)
    p=ready_prefix(f,columns,order,x)
    p>0 || return Main.AdaptiveFtran.upper!(x,nothing,f,columns,order,sparse)
    # The unmodified scalar kernel handles every scatter, in the same order.
    Main.AdaptiveStages.upper_single!(x,f.upper,view(columns,p+1:length(columns)),order,sparse)
    cache=Main.PairedSingletonCache.CACHE.diagonal
    for j in p:-1:1
        id=order.order[j]
        d=cache[id]
        if iszero(d) || !isfinite(d)
            # Continue from the first unprocessed column, never repeat a scatter.
            return Main.AdaptiveStages.upper_single!(x,f.upper,view(columns,1:j),order,sparse)
        end
        x[id]=x[id]/d
    end
    x
end
