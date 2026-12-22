const S=Main.PairedRhsSimd
const P=Main.PackedPair
const A=Main.AdaptiveFtran
const F=Main.PairedRhsFixed
const ARMS=["reference","control","simd","batch8","fused","fused8"]
@inline eligible(mode,d,s,from,to,n)= Sys.ARCH===:aarch64 && mode isa Val{false} &&
    !A.AUDIT && d isa Vector{P.Lane} && s isa Vector{P.Lane} &&
    from isa Vector{Int} && to isa Vector{Int} &&
    n==length(d)==length(s)==length(from)==length(to) &&
    !Base.mightalias(d,s) && !Base.mightalias(d,from) && !Base.mightalias(d,to)
@inline function can_fuse(e,d,s,from,to,pos)
    isnothing(e) && return false
    z=e.spike
    isnothing(e.destination) && z isa Vector{Float64} && pos isa Vector{Int} &&
        length(z)==length(d)==length(pos) && !Base.mightalias(d,pos) &&
        !Base.mightalias(s,z) && !Base.mightalias(d,z) && !Base.mightalias(z,from) &&
        !Base.mightalias(z,to) && !Base.mightalias(z,pos)
end
# The four ordinary vector lengths have already been checked. Both indirect
# indices must still pass their individual bounds checks, in the original order.
@inline function move!(d,s,from,to,pos,z,i,::Val{fuse}) where fuse
    j=@inbounds from[i]
    v=s[j]
    k=@inbounds to[i]
    d[k]=v
    if fuse
        # A left inverse proves uniqueness of every output slot. If it fails
        # even once, reread the fully written destination via the original save.
        @inbounds z[i]=P.firstlane(v)
        return v,(@inbounds pos[k])==i
    end
    v,true
end
function loop!(d,s,from,to,pos,z,::Val{batch},fuse::Val{write}) where {batch,write}
    c=bad=S.Zero
    zx=zy=UInt64(0)
    count=0; n=length(d); ok=write
    if batch
        for i in 1:8:n-7
            ax=ay=UInt64(0)
            Base.Cartesian.@nexprs 8 q -> begin
                v_q,valid=move!(d,s,from,to,pos,z,i+q-1,fuse)
                ok &= valid
                ax |= reinterpret(UInt64,P.firstlane(v_q))
                ay |= reinterpret(UInt64,P.secondlane(v_q))
            end
            if (ax|ay)<<1 == 0
                zx|=ax; zy|=ay
            else
                Base.Cartesian.@nexprs 8 q -> begin
                    c,bad=S.reducepair(v_q,c,bad)
                end
                count+=8
            end
        end
    end
    for i in (batch ? n-n%8+1 : 1):n
        v,valid=move!(d,s,from,to,pos,z,i,fuse)
        ok &= valid
        c,bad=S.reducepair(v,c,bad)
        count+=1
    end
    ((bad[1].value|zx)==0,(bad[2].value|zy)==0,count-Int(c[1].value),count-Int(c[2].value),ok)
end
@inline function permute!(arm,d,s,from,to,pos,z)
    arm==3 && return loop!(d,s,from,to,pos,z,Val(false),Val(false))
    arm==4 && return loop!(d,s,from,to,pos,z,Val(true),Val(false))
    arm==5 && return loop!(d,s,from,to,pos,z,Val(false),Val(true))
    arm==6 && return loop!(d,s,from,to,pos,z,Val(true),Val(true))
    error("Unknown arm")
end
