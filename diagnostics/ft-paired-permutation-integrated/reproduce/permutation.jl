module PairedPermutation
const S=Main.PairedRhsSimd
const P=Main.PackedPair
const A=Main.AdaptiveFtran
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

# Both maps and the inverse have the checked common length. Keep both
# indirect accesses checked, in the same order as in the original loop.
function permute!(d,s,from,to,pos,z)
    c=bad=S.Zero
    n=length(d)
    ok=true
    for i in 1:n
        j=@inbounds from[i]
        v=s[j]
        k=@inbounds to[i]
        d[k]=v
        @inbounds z[i]=P.firstlane(v)
        # A left inverse proves uniqueness. On failure the caller gathers
        # the spike from the completed destination, preserving last writes.
        ok &= (@inbounds pos[k])==i
        c,bad=S.reducepair(v,c,bad)
    end
    (bad[1].value==0,bad[2].value==0,n-Int(c[1].value),n-Int(c[2].value),ok)
end
end
