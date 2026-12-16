module PairedUpperTail

const P = Main.PackedPair
const O = Main.PairedUpperKernel

@inline function scatter!(mode,data,ids,coeff,n,values,group)
    # Fetch two terms together, but apply each in order even for repeated rows.
    @inbounds for k in 1:2:n-1
        r1,r2 = ids[k],ids[k+1]
        c1,c2 = coeff[k],coeff[k+1]
        P.apply!(mode,data,r1,c1,values,group)
        P.apply!(mode,data,r2,c2,values,group)
    end
    if isodd(n)
        @inbounds P.apply!(mode,data,ids[n],coeff[n],values,group)
    end
    return nothing
end

# Only the already certified leading singletons are deferred to the output pass.
function tail!(data,mode,upper,columns,order,sx,sy,prefix)
    for slot in lastindex(columns):-1:(prefix+1)
        j = columns[slot]
        id = order.order[j]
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
                scatter!(mode,data,ids,coeff,last-1,values,Val(4))
            elseif ax
                scatter!(mode,data,ids,coeff,last-1,values,Val(2))
            elseif ay
                scatter!(mode,data,ids,coeff,last-1,values,Val(3))
            end
        end
    end
    return nothing
end

end
