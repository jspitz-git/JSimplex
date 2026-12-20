const S=Main.PairedRhsSimd
const P=Main.PackedPair
const ARMS=["reference","control","indexed","store","fixed","memory"]

@inline flags(c,bad,n)=(bad[1].value==0,bad[2].value==0,n-Int(c[1].value),n-Int(c[2].value))

# ready checks all lengths, the element types and the ordinary Vector layout.
# eachindex(data,o) covers the order read and output write. The permuted
# index still goes through an explicit bounds check before all three reads.
function indexed!(data,base,a,b,::Val{store}) where store
    o=base.row_order
    sc=base.scaling
    c=bad=S.Zero
    GC.@preserve data begin
        pd=pointer(data)
        for i in eachindex(data,o)
            j=@inbounds o[i]
            checkbounds(sc,j)
            v=S.readpair(j,a,b,sc)
            if store
                unsafe_store!(pd,v,i)
            else
                @inbounds data[i]=v
            end
            c,bad=S.reducepair(v,c,bad)
        end
    end
    flags(c,bad,length(data))
end

@inline memget(x,i)=Core.memoryrefget(Core.memoryrefnew(x,i,false),:not_atomic,false)
@inline memstore!(x,v,i)=Core.memoryrefset!(Core.memoryrefnew(x,i,false),v,:not_atomic,false)
@inline handle(x,::Val{true})=x.ref
@inline handle(x,::Val{false})=pointer(x)
# No resizing, callbacks or escaped handles. Ordinary Float64 and Int vectors
# only. References start at each vector's first element, including any offset.
function fixed!(data,base,a,b,kind::Val{memory}) where memory
    o=base.row_order
    sc=base.scaling
    c=bad=S.Zero
    GC.@preserve data o sc a b begin
        pa=handle(a,kind); pb=handle(b,kind); ps=handle(sc,kind)
        po=handle(o,kind); pd=handle(data,kind)
        for i in eachindex(data,o)
            j=memory ? memget(po,i) : unsafe_load(po,i)
            checkbounds(sc,j)
            if memory
                scale=memget(ps,j)
                v=P.pack(memget(pa,j)*scale,memget(pb,j)*scale)
                memstore!(pd,v,i)
            else
                scale=unsafe_load(ps,j)
                v=P.pack(unsafe_load(pa,j)*scale,unsafe_load(pb,j)*scale)
                unsafe_store!(pd,v,i)
            end
            c,bad=S.reducepair(v,c,bad)
        end
    end
    flags(c,bad,length(data))
end
@inline function input!(arm,data,base,a,b)
    if arm<=2 || Sys.ARCH!==:aarch64 || !S.ready(data,base,a,b)
        return S.prepare!(data,base,a,b)
    end
    arm==3 && return indexed!(data,base,a,b,Val(false))
    arm==4 && return indexed!(data,base,a,b,Val(true))
    arm==5 && return fixed!(data,base,a,b,Val(false))
    arm==6 && return fixed!(data,base,a,b,Val(true))
    error("Unknown arm")
end
