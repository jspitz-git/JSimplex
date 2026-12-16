const F = Main.PairedUpperFusion
const P = Main.PackedPair
const K = Main.PairedSingletonCache
const O = Main.PairedUpperKernel
const T = Main.PairedUpperTail
const ARMS = ["reference","while","short","four","odd_first","gather",
              "prefetch2","prefetch8","prefetch16","prefetch8_while","prefetch8_short",
              "prefetch8_four","prefetch8_odd_first","prefetch8_gather"]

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

@inline function updated(mode,dest,c,values,::Val{g}) where g
    if g == 4
        return P.subtract_pair(mode,dest,P.pack(c,c),values)
    elseif g == 2
        return P.pack(P.firstlane(dest)-c*P.firstlane(values),P.secondlane(dest))
    else
        return P.pack(P.firstlane(dest),P.secondlane(dest)-c*P.secondlane(values))
    end
end

@inline function scatter!(::Val{variant},mode,data,ids,coeff,n,values,group) where variant
    @inbounds if variant == 1
        k = 1
        while k < n
            pair!(mode,data,ids,coeff,k,values,group)
            k += 2
        end
        k == n && P.apply!(mode,data,ids[k],coeff[k],values,group)
    elseif variant == 2
        if n == 1
            P.apply!(mode,data,ids[1],coeff[1],values,group)
        elseif n == 2
            pair!(mode,data,ids,coeff,1,values,group)
        else
            T.scatter!(mode,data,ids,coeff,n,values,group)
        end
    elseif variant == 3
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
    elseif variant == 4
        # For odd lengths the extra coefficient is at the start of the loop.
        if isodd(n)
            P.apply!(mode,data,ids[1],coeff[1],values,group)
        end
        k = 1 + isodd(n)
        while k < n
            pair!(mode,data,ids,coeff,k,values,group)
            k += 2
        end
    elseif variant == 5
        for k in 1:2:n-1
            r1,r2 = ids[k],ids[k+1]
            c1,c2 = coeff[k],coeff[k+1]
            a,b = data[r1],data[r2]
            x = updated(mode,a,c1,values,group)
            data[r1] = x
            data[r2] = updated(mode,r1 == r2 ? x : b,c2,values,group)
        end
        isodd(n) && P.apply!(mode,data,ids[n],coeff[n],values,group)
    else
        T.scatter!(mode,data,ids,coeff,n,values,group)
    end
    return nothing
end

@inline function solve!(::Val{arm},data,mode,upper,columns,order,sx,sy,prefix) where arm
    if arm == 1
        return T.tail!(data,mode,upper,columns,order,sx,sy,prefix)
    end
    variant = arm <= 6 ? arm-1 : max(0,arm-9)
    distance = arm <= 6 ? 0 : arm == 7 ? 2 : arm == 9 ? 16 : 8
    return trial!(Val(variant),Val(distance),data,mode,upper,columns,order,sx,sy,prefix)
end

function trial!(variant,::Val{distance},data,mode,upper,columns,order,sx,sy,prefix) where distance
    for slot in lastindex(columns):-1:(prefix+1)
        if distance > 0 && slot > prefix + distance
            future = upper[columns[slot-distance]]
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
                scatter!(variant,mode,data,ids,coeff,last-1,values,Val(4))
            elseif ax
                scatter!(variant,mode,data,ids,coeff,last-1,values,Val(2))
            elseif ay
                scatter!(variant,mode,data,ids,coeff,last-1,values,Val(3))
            end
        end
    end
    return nothing
end
