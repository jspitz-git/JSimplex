module PairedUpperMaterialization

const K = Main.PairedSingletonCache
const V = Main.PairedUpperTraversal
const P = Main.PackedPair

struct Output
    out::Vector{Float64}
    tau::Vector{Float64}
    work::Vector{Float64}
    second_work::Vector{Float64}
end

Output(n) = Output(ntuple(_ -> Vector{Float64}(undef,n),4)...)
snapshot(s::Output) = Output(copy(s.out),copy(s.tau),copy(s.work),copy(s.second_work))

@inline function store!(s::Output,dest,physical,x,y)
    s.out[dest] = x
    s.tau[dest] = y
    s.work[physical] = x
    s.second_work[physical] = y
    return nothing
end

function emit!(data,destinations,order,result,first,last)
    for column in first:last
        dest = destinations[column]
        physical = order.order[column]
        value = data[physical]
        store!(result,dest,physical,P.firstlane(value),P.secondlane(value))
    end
    return nothing
end

function reference!(mode,data,upper,columns,order,sx,sy,cache,destinations,prefix,result)
    K.cached!(mode,data,upper,columns,order,sx,sy,cache)
    return emit!(data,destinations,order,result,1,length(data))
end

function paired!(mode,data,upper,columns,order,sx,sy,cache,destinations,prefix,result)
    V.paired!(mode,data,upper,columns,order,sx,sy,cache)
    return emit!(data,destinations,order,result,1,length(data))
end

function fused!(mode,data,upper,columns,order,sx,sy,cache,destinations,prefix,result)
    # Complete the original reverse solve for every other column.
    # No remaining column can scatter once this loop finishes.
    for slot in lastindex(columns):-1:(prefix+1)
        j = columns[slot]
        id = order.order[j]
        d = @inbounds cache[id]
        V.step!(mode,data,upper,j,id,d,order,sx,sy)
    end
    # The skipped initial run contains only certified singleton diagonals.
    # Divide with the original Float64 operations as each output is emitted.
    for column in 1:prefix
        dest = destinations[column]
        physical = order.order[column]
        value = data[physical]
        d = @inbounds cache[physical]
        x = P.firstlane(value)/d
        y = P.secondlane(value)/d
        store!(result,dest,physical,x,y)
    end
    return emit!(data,destinations,order,result,prefix+1,length(data))
end

end
