module PairedUpperKernel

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

end
