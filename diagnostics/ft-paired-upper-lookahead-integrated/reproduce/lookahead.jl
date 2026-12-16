module PairedUpperLookahead

const P = Main.PackedPair
const O = Main.PairedUpperKernel

@inline function hint(x::Vector)
    # Only issue a read hint on an existing array. Neither array is mutated.
    if Sys.WORD_SIZE == 64 && Sys.ARCH === :aarch64 && !isempty(x)
        GC.@preserve x ccall("llvm.prefetch.p0", llvmcall, Cvoid,
                             (Ptr{Cvoid},Int32,Int32,Int32),pointer(x),0,3,1)
    end
    return nothing
end

@inline function pair!(mode,data,ids,coeff,k,values,group)
    @inbounds begin
        r1,r2 = ids[k],ids[k+1]
        c1,c2 = coeff[k],coeff[k+1]
        P.apply!(mode,data,r1,c1,values,group)
        P.apply!(mode,data,r2,c2,values,group)
    end
    return nothing
end

@inline function scatter!(mode,data,ids,coeff,n,values,group)
    # Keep dependent writes in column order even when target rows repeat.
    @inbounds begin
        k = 1
        while k+3 <= n
            r1,r2,r3,r4 = ids[k],ids[k+1],ids[k+2],ids[k+3]
            c1,c2,c3,c4 = coeff[k],coeff[k+1],coeff[k+2],coeff[k+3]
            P.apply!(mode,data,r1,c1,values,group)
            P.apply!(mode,data,r2,c2,values,group)
            P.apply!(mode,data,r3,c3,values,group)
            P.apply!(mode,data,r4,c4,values,group)
            k += 4
        end
        k < n && pair!(mode,data,ids,coeff,k,values,group)
        isodd(n) && P.apply!(mode,data,ids[n],coeff[n],values,group)
    end
    return nothing
end

function tail!(data,mode,upper,columns,order,sx,sy,prefix)
    for slot in lastindex(columns):-1:(prefix+1)
        # Descending slots. Never look into the deferred singleton prefix.
        if Sys.WORD_SIZE == 64 && Sys.ARCH === :aarch64 && slot > prefix + 16
            future = upper[columns[slot-16]]
            hint(future.indices.ids)
            hint(future.values)
        end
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
