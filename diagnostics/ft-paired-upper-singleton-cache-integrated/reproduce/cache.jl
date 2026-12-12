module PairedSingletonCache

const JS=Main.JS
const P=Main.PackedPair
const Original=Main.PairedUpperKernel

mutable struct Cache
    factor::WeakRef
    upper::WeakRef
    order::WeakRef
    diagonal::Vector{Float64}
    age::Int
    valid::Bool
    pending::Bool
end
const CACHE=Cache(WeakRef(nothing),WeakRef(nothing),WeakRef(nothing),Float64[],-1,false,false)

@inline function singleton(col,id,order)
    ids=col.indices.ids
    if length(ids)==1 && ids[1]==id && col.indices.order===order && length(col.values)==1
        d=col.values[1]
        isfinite(d) && !iszero(d) && return d
    end
    return 0.0
end

function rebuild!(diag,upper,columns,order)
    fill!(resize!(diag,length(order.order)),0.0)
    for j in columns
        id=order.order[j]
        diag[id]=singleton(upper[j],id,order)
    end
    return diag
end

@inline function owns(c,f,order)
    return c.factor.value===f && c.upper.value===f.upper && c.order.value===order
end

function prepare!(f,columns,order,data)
    rows=f.row_cache
    n=length(f.upper)
    if !(rows.upper_prefix_safe && !rows.upper_dirty && columns===rows.active_upper &&
         length(columns)==length(order.order)==length(data)==n)
        return false
    end
    c=CACHE
    age=length(f.updates)
    if !(owns(c,f,order) && c.valid && c.age==age)
        c.valid=false
        rebuild!(c.diagonal,f.upper,columns,order)
        c.factor=WeakRef(f)
        c.upper=WeakRef(f.upper)
        c.order=WeakRef(order)
        c.age=age
        c.valid=true
    end
    return true
end

# Invalidate before the original dirty refresh. It may publish the
# next age through the already certified support-based refresh.
function dirty!(f)
    c=CACHE
    order=JS._upper_order(f.upper)
    matched=order !== nothing && owns(c,f,order)
    c.pending=matched && c.valid && c.age+1==length(f.updates)
    matched && (c.valid=false)
    columns=Main.DiagonalSigns.dirty!(f)
    CACHE.pending=false
    return columns
end

# Called only from the successful, previously certified support refresh.
function publish!(f,first,last)
    c=CACHE
    c.pending || return nothing
    rows=f.row_cache
    order=JS._upper_order(f.upper)
    if owns(c,f,order) && rows.upper_prefix_safe && !rows.upper_dirty &&
            length(c.diagonal)==length(rows.active_upper)==last
        for cid in f.support
            j=f.positions[cid]
            if first<=j<last
                id=order.order[j]
                c.diagonal[id]=singleton(f.upper[j],id,order)
            end
        end
        id=order.order[last]
        c.diagonal[id]=singleton(f.upper[last],id,order)
        c.age=length(f.updates)
        c.valid=true
    end
    return nothing
end

function cached!(mode,data,upper,columns,order,sx,sy,cache)
    for j in Iterators.reverse(columns)
        id=order.order[j]
        d=@inbounds cache[id]
        if iszero(d)
            Original.physical!(mode,data,upper,(j,),order,sx,sy)
        else
            a=P.firstlane(data[id])/d
            b=P.secondlane(data[id])/d
            data[id]=P.pack(a,b)
        end
    end
    return nothing
end

@inline function upper!(mode,data,f,columns,order,sx,sy)
    ready=prepare!(f,columns,order,data)
    if ready
        cached!(mode,data,f.upper,columns,order,sx,sy,CACHE.diagonal)
    else
        Main.PairedUpperKernel.physical!(mode,data,f.upper,columns,order,sx,sy)
    end
    return nothing
end

function reset!()
    c=CACHE
    c.valid=false
    c.pending=false
    c.age=-1
    c.factor=WeakRef(nothing)
    c.upper=WeakRef(nothing)
    c.order=WeakRef(nothing)
    c.diagonal=Float64[]
    return nothing
end

end
