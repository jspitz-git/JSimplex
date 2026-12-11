module DiagonalScreen

const P = Main.PackedPair
const JS = Main.JS

@inline function scatter_prefix!(mode, data, ids, coeff, last, values, group)
    @inbounds for k in 1:last
        P.apply!(mode,data,ids[k],coeff[k],values,group)
    end
    return nothing
end

function physical!(mode, data, upper, columns, order, sx, sy)
    for j in Iterators.reverse(columns)
        col = upper[j]
        diag = order.order[j]
        ids = col.indices.ids
        last = length(ids)
        if last == 0 || ids[last] != diag || col.indices.order !== order
            d = JS._upper_diagonal(col,j)
            a = P.firstlane(data[diag])/d
            b = P.secondlane(data[diag])/d
            values = P.pack(a,b)
            data[diag] = values
            ax = !sx || !iszero(a)
            ay = !sy || !iszero(b)
            if ax && ay
                P.upper_column!(mode,col,diag,data,values,Val(4))
            elseif ax
                P.upper_column!(mode,col,diag,data,values,Val(2))
            elseif ay
                P.upper_column!(mode,col,diag,data,values,Val(3))
            end
        else
            coeff = col.values
            d = coeff[last]
            a = P.firstlane(data[diag])/d
            b = P.secondlane(data[diag])/d
            values = P.pack(a,b)
            data[diag] = values
            if last > 1
                ax = !sx || !iszero(a)
                ay = !sy || !iszero(b)
                if ax && ay
                    scatter_prefix!(mode,data,ids,coeff,last-1,values,Val(4))
                elseif ax
                    scatter_prefix!(mode,data,ids,coeff,last-1,values,Val(2))
                elseif ay
                    scatter_prefix!(mode,data,ids,coeff,last-1,values,Val(3))
                end
            end
        end
    end
    return nothing
end

function census!(mode, data, upper, columns, order, sx, sy)
    plus = minus = diagonal_only = noncanonical = different_map = 0
    neither = first_only = second_only = both = 0
    entries = structural = lane_updates = 0
    for j in Iterators.reverse(columns)
        col = upper[j]
        diag = order.order[j]
        ids = col.indices.ids
        d = JS._upper_diagonal(col,j)
        plus += d == 1.0
        minus += d == -1.0
        canonical = !isempty(ids) && ids[end] == diag
        noncanonical += !canonical
        different_map += col.indices.order !== order
        nterms = canonical ? length(ids)-1 : count(!=(diag), ids)
        diagonal_only += nterms == 0
        structural += nterms
        a = P.firstlane(data[diag])/d
        b = P.secondlane(data[diag])/d
        values = P.pack(a,b)
        data[diag] = values
        ax = !sx || !iszero(a)
        ay = !sy || !iszero(b)
        if ax && ay
            both += 1
            entries += nterms
            lane_updates += 2nterms
            P.upper_column!(mode,col,diag,data,values,Val(4))
        elseif ax
            first_only += 1
            entries += nterms
            lane_updates += nterms
            P.upper_column!(mode,col,diag,data,values,Val(2))
        elseif ay
            second_only += 1
            entries += nterms
            lane_updates += nterms
            P.upper_column!(mode,col,diag,data,values,Val(3))
        else
            neither += 1
        end
    end
    return (; plus, minus, diagonal_only, noncanonical, different_map,
            neither, first_only, second_only, both, entries, structural, lane_updates)
end

same_bits(a,b) = reinterpret(UInt64,a) == reinterpret(UInt64,b)

function fixture!()
    order = JS.UpperRowOrder(4)
    other = JS.UpperRowOrder([1,2,4,3], [1,2,4,3])
    col(ids, vals, map=order) =
        JS.PackedUpperColumn{Float64}(JS.UpperRowIndices(ids,map),vals)
    mode = Val(false)
    for upper in (
        [col([1],[-1.]), col([1,2],[0.,2.]), col([2,3],[2.,-3.]), col([3,4],[-1.,4.])],
        [col([1],[-1.]), col([1,2],[0.,2.]), col([2,3],[2.,-3.]), col([4],[4.],other)],
        [col(Int[],Float64[]), col([2],[Inf]), col([2],[-0.]), col([3,4],[0.,-1.])]
    ), sx in (false,true), sy in (false,true)
        seed = [P.pack(-0.,0.), P.pack(0.,nextfloat(0.)), P.pack(2.,-2.), P.pack(-1.,0.0)]
        a,b,c = copy(seed),copy(seed),copy(seed)
        P.upper!(mode,a,upper,1:4,order,sx,sy)
        physical!(mode,b,upper,1:4,order,sx,sy)
        census!(mode,c,upper,1:4,order,sx,sy)
        @assert same_bits(a,b)
        @assert same_bits(a,c)
    end
    return 12
end

const SAMPLES = Dict{String,Any}[]
const CALLS = Ref(0)
const FIXTURES = Ref(0)

function sample!(mode,data,f,columns,order,sx,sy)
    Main.ForwardProfile.ACTIVE[] || return
    call = (CALLS[] += 1)
    (call - 1) % 247 == 0 || return
    upper = f.upper
    ref = copy(data)
    trial = copy(data)
    count = census!(mode,trial,upper,columns,order,sx,sy)
    P.upper!(mode,ref,upper,columns,order,sx,sy)
    @assert same_bits(ref,trial)
    copyto!(trial,data)
    physical!(mode,trial,upper,columns,order,sx,sy)
    @assert same_bits(ref,trial)
    total = length(columns)
    @assert count.both + count.first_only + count.second_only + count.neither == total
    @assert 0 <= count.entries <= count.structural
    times = zeros(Int,2,2)
    for (pair,arms) in enumerate(((1,2),(2,1)))
        for rep in 1:6, arm in arms
            copyto!(trial,data)
            start = time_ns()
            if arm == 1
                P.upper!(mode,trial,upper,columns,order,sx,sy)
            else
                physical!(mode,trial,upper,columns,order,sx,sy)
            end
            times[arm,pair] += time_ns()-start
        end
        @assert same_bits(trial,ref)
    end
    bytes_ref = @allocated P.upper!(mode,copyto!(trial,data),upper,columns,order,sx,sy)
    bytes_candidate = @allocated physical!(mode,copyto!(trial,data),upper,columns,order,sx,sy)
    push!(SAMPLES, merge(Dict{String,Any}(string(k)=>v for (k,v) in pairs(count)), Dict(
        "call"=>call, "age"=>length(f.updates), "columns"=>total, "dimension"=>length(data),
        "skip_zero_first"=>sx, "skip_zero_second"=>sy, "reference_ns"=>times[1,:],
        "physical_ns"=>times[2,:], "repeats"=>6, "reference_allocated_bytes"=>bytes_ref,
        "physical_allocated_bytes"=>bytes_candidate)))
    return nothing
end

report() = Dict("paired_calls"=>CALLS[], "fixtures"=>FIXTURES[], "samples"=>SAMPLES)
end
