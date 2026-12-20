module PairedRhsFixed

const S=Main.PairedRhsSimd
const P=Main.PackedPair

@inline ready(data,base,a,b) = Sys.ARCH === :aarch64 && S.ready(data,base,a,b)
@inline flags(c,bad,n)=(bad[1].value==0,bad[2].value==0,n-Int(c[1].value),n-Int(c[2].value))

# ready establishes ordinary, equally sized 1:n vectors. eachindex covers
# the order read and destination write. The permuted index must still pass
# checkbounds before any of the three input loads. No pointer escapes.
function fixed!(data,base,a,b)
    o=base.row_order
    sc=base.scaling
    c=bad=S.Zero
    GC.@preserve data o sc a b begin
        pa=pointer(a); pb=pointer(b); ps=pointer(sc)
        po=pointer(o); pd=pointer(data)
        for i in eachindex(data,o)
            j=unsafe_load(po,i)
            checkbounds(sc,j)
            scale=unsafe_load(ps,j)
            v=P.pack(unsafe_load(pa,j)*scale,unsafe_load(pb,j)*scale)
            unsafe_store!(pd,v,i)
            c,bad=S.reducepair(v,c,bad)
        end
    end
    flags(c,bad,length(data))
end

@inline function prepare!(data,base,a,b)
    return ready(data,base,a,b) ? fixed!(data,base,a,b) : S.prepare!(data,base,a,b)
end
end
