module PairedRhsPostGuard
const S=Main.PairedRhsSimd
const P=Main.PackedPair
const F=Main.PairedRhsFixed

# Performance heuristic only. F.ready guarantees equal, ordinary vectors.
# The last sample ends at 31*floor(n/32)+32 <= n.
function sparse_input(a,b)
    n=length(a)
    n>=32768 || return false
    step=n÷32
    used=0
    @inbounds for k in 0:31
        for j in k*step+1:k*step+32
            used+=(reinterpret(UInt64,a[j])|reinterpret(UInt64,b[j]))<<1 != 0
        end
        used>20 && return false
    end
    true
end

@inline use_sparse(data,base,a,b)=F.ready(data,base,a,b) && sparse_input(a,b)

function sparse!(data,base,a,b)
    o=base.row_order
    sc=base.scaling
    c=bad=S.Zero
    zx=zy=UInt64(0)
    count=0
    GC.@preserve data o sc a b begin
        pa=pointer(a); pb=pointer(b); ps=pointer(sc)
        po=pointer(o); pd=pointer(data)
        for i in eachindex(data,o)
            j=unsafe_load(po,i)
            checkbounds(sc,j)
            x=unsafe_load(pa,j)
            y=unsafe_load(pb,j)
            scale=unsafe_load(ps,j)
            x*=scale; y*=scale
            ux=reinterpret(UInt64,x); uy=reinterpret(UInt64,y)
            if (ux|uy)<<1 == 0
                # Both scaled values are zeros. Keep each sign for the seed
                # safety test, but omit this pair from both nonzero counts.
                zx|=ux; zy|=uy
                unsafe_store!(pd,P.pack(x,y),i)
            else
                v=P.pack(x,y)
                unsafe_store!(pd,v,i)
                c,bad=S.reducepair(v,c,bad)
                count+=1
            end
        end
    end
    ((bad[1].value|zx)==0,(bad[2].value|zy)==0,count-Int(c[1].value),count-Int(c[2].value))
end

@inline function prepare!(data,base,a,b)
    return use_sparse(data,base,a,b) ? sparse!(data,base,a,b) : F.prepare!(data,base,a,b)
end
end
