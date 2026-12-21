const S=Main.PairedRhsSimd
const P=Main.PackedPair
const F=Main.PairedRhsFixed
const ARMS=["reference","control","post","stream","post_guard","stream_guard"]
const INF=0x7ff0000000000000

# Only strictly positive finite Float64 scales preserve both signs of zero.
# Subtract in unsigned arithmetic so +0 wraps and fails the comparison.
@inline positive(x)=reinterpret(UInt64,x)-UInt64(1)<INF-UInt64(1)

# Performance heuristic only. All selected kernels still process every row.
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

function sparse!(data,base,a,b,::Val{stream}) where stream
    o=base.row_order
    sc=base.scaling
    c=bad=S.Zero
    zx=zy=UInt64(0)
    invalid=false
    count=0
    GC.@preserve data o sc a b begin
        pa=pointer(a); pb=pointer(b); ps=pointer(sc)
        po=pointer(o); pd=pointer(data)
        for i in eachindex(data,o)
            j=unsafe_load(po,i)
            checkbounds(sc,j)
            x=unsafe_load(pa,j)
            y=unsafe_load(pb,j)
            if stream
                # Check all scales once, in storage order, before accepting
                # any result. Recompute from the original RHS on failure.
                invalid |= !positive(unsafe_load(ps,i))
            else
                scale=unsafe_load(ps,j)
                x*=scale; y*=scale
            end
            ux=reinterpret(UInt64,x); uy=reinterpret(UInt64,y)
            if (ux|uy)<<1 == 0
                zx|=ux; zy|=uy
                unsafe_store!(pd,P.pack(x,y),i)
            else
                if stream
                    scale=unsafe_load(ps,j)
                    x*=scale; y*=scale
                end
                v=P.pack(x,y)
                unsafe_store!(pd,v,i)
                c,bad=S.reducepair(v,c,bad)
                count+=1
            end
        end
    end
    invalid && return F.fixed!(data,base,a,b)
    ((bad[1].value|zx)==0,(bad[2].value|zy)==0,count-Int(c[1].value),count-Int(c[2].value))
end

@inline function input!(arm,data,base,a,b)
    if arm<=2 || !F.ready(data,base,a,b)
        return F.prepare!(data,base,a,b)
    end
    arm>=5 && !sparse_input(a,b) && return F.fixed!(data,base,a,b)
    if arm==3 || arm==5
        return sparse!(data,base,a,b,Val(false))
    elseif arm==4 || arm==6
        return sparse!(data,base,a,b,Val(true))
    end
    error("Unknown arm")
end
