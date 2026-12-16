const F = Main.PairedUpperFusion
const P = Main.PackedPair
const K = Main.PairedSingletonCache
const O = Main.PairedUpperKernel

function tail!(::Val{1},data,mode,upper,columns,order,sx,sy,cache,prefix)
    for slot in lastindex(columns):-1:(prefix+1)
        j = columns[slot]
        id = order.order[j]
        d = @inbounds cache[id]
        F.step!(mode,data,upper,j,id,d,order,sx,sy)
    end
    return nothing
end

function tail!(::Val{2},data,mode,upper,columns,order,sx,sy,cache,prefix)
    O.physical!(mode,data,upper,view(columns,prefix+1:lastindex(columns)),order,sx,sy)
    return nothing
end

@inline function scatter!(arm::Val{a},mode,data,ids,coeff,n,values,group::Val{g}) where {a,g}
    if a == 5 || a == 8 || (a == 9 && g == 4)
        # Separate the loads of ids and coefficients, keep the exact order of writes.
        @inbounds for k in 1:2:n-1
            r1,r2 = ids[k],ids[k+1]
            c1,c2 = coeff[k],coeff[k+1]
            P.apply!(mode,data,r1,c1,values,group)
            P.apply!(mode,data,r2,c2,values,group)
        end
        if isodd(n)
            @inbounds P.apply!(mode,data,ids[n],coeff[n],values,group)
        end
    elseif g == 4 || a == 6 || a == 7
        O.scatter_prefix!(mode,data,ids,coeff,n,values,group)
    else
        scalar = reinterpret(Float64,data)
        x = g == 2 ? P.firstlane(values) : P.secondlane(values)
        if a == 9
            @inbounds for k in 1:2:n-1
                i,j = 2*ids[k] - (g == 2),2*ids[k+1] - (g == 2)
                c1,c2 = coeff[k],coeff[k+1]
                scalar[i] -= c1*x
                scalar[j] -= c2*x
            end
            if isodd(n)
                @inbounds scalar[2*ids[n] - (g == 2)] -= coeff[n]*x
            end
        else
            @inbounds for k in 1:n
                index = 2*ids[k] - (g == 2)
                scalar[index] -= coeff[k]*x
            end
        end
    end
    return nothing
end

function tail!(arm::Val{a},data,mode,upper,columns,order,sx,sy,cache,prefix) where a
    for slot in lastindex(columns):-1:(prefix+1)
        j = columns[slot]
        id = order.order[j]
        if a == 3 || a == 6 || a == 8
            d = @inbounds cache[id]
            if !iszero(d)
                F.singleton!(data,id,d)
                continue
            end
        end
        col = upper[j]
        ids = col.indices.ids
        last = length(ids)
        if last == 0 || ids[last] != id || col.indices.order !== order
            O.physical!(mode,data,upper,(j,),order,sx,sy)
            continue
        end
        coeff = col.values
        d = coeff[last]
        x = P.firstlane(data[id])/d
        y = P.secondlane(data[id])/d
        values = P.pack(x,y)
        data[id] = values
        if last > 1
            ax = !sx || !iszero(x)
            ay = !sy || !iszero(y)
            if ax && ay
                scatter!(arm,mode,data,ids,coeff,last-1,values,Val(4))
            elseif ax
                scatter!(arm,mode,data,ids,coeff,last-1,values,Val(2))
            elseif ay
                scatter!(arm,mode,data,ids,coeff,last-1,values,Val(3))
            end
        end
    end
    return nothing
end
