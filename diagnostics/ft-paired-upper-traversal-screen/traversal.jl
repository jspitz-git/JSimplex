module PairedUpperTraversal

const K = Main.PairedSingletonCache
const P = Main.PackedPair
const Original = Main.PairedUpperKernel

@inline function singleton!(data,id,d)
    values = data[id]
    data[id] = P.pack(P.firstlane(values)/d,P.secondlane(values)/d)
    return nothing
end

@inline function step!(mode,data,upper,j,id,d,order,sx,sy)
    if iszero(d)
        Original.physical!(mode,data,upper,(j,),order,sx,sy)
    else
        singleton!(data,id,d)
    end
    return nothing
end

# A common test for two singleton slots. With a miss, preserve the
# original descending sequence and read each RHS only when needed.
function paired!(mode,data,upper,columns,order,sx,sy,cache)
    i = lastindex(columns)
    while i >= 2
        j = columns[i]
        next_j = columns[i-1]
        id = order.order[j]
        next_id = order.order[next_j]
        d = @inbounds cache[id]
        next_d = @inbounds cache[next_id]
        if iszero(d) | iszero(next_d)
            step!(mode,data,upper,j,id,d,order,sx,sy)
            step!(mode,data,upper,next_j,next_id,next_d,order,sx,sy)
        else
            singleton!(data,id,d)
            singleton!(data,next_id,next_d)
        end
        i -= 2
    end
    if i == 1
        j = columns[1]
        id = order.order[j]
        d = @inbounds cache[id]
        step!(mode,data,upper,j,id,d,order,sx,sy)
    end
    return nothing
end

function reused!(mode,data,upper,columns,order,sx,sy,cache)
    for j in Iterators.reverse(columns)
        id = order.order[j]
        d = @inbounds cache[id]
        if iszero(d)
            physical_column!(mode,data,upper,j,id,order,sx,sy)
        else
            singleton!(data,id,d)
        end
    end
    return nothing
end

# Take the exact one-column body and reuse the diagonal row already read
# by the caller. All checks, arithmetic and scatter branches stay in place.
function install_column!(path)
    mod = only(x for x in Meta.parseall(read(path,String)).args if Meta.isexpr(x,:module))
    method = only(x for x in mod.args[end].args if Meta.isexpr(x,:function) &&
        x.args[1] == :(physical!(mode,data,upper,columns,order,sx,sy)))
    column_body = only(x for x in method.args[end].args if Meta.isexpr(x,:for)).args[end]
    i = only(findall(==(:(diag = order.order[j])),column_body.args))
    deleteat!(column_body.args,i)
    # Evaluate in the original module to keep helper bindings.
    Core.eval(Original,:(function traversal_column!(mode,data,upper,j,diag,order,sx,sy)
        $column_body
        return nothing
    end))
    Core.eval(@__MODULE__,:(const physical_column! = Original.traversal_column!))
    return nothing
end

end
