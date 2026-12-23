module PairedPermutationFixed
const S=Main.PairedRhsSimd
const P=Main.PackedPair

# The fused path has already checked lengths, vector types and aliasing.
# Check each indirect index before using it, including the inverse lookup.
function permute!(d,s,from,to,pos,z)
    c=bad=S.Zero
    ok=true
    n=length(d)
    GC.@preserve d s from to pos z begin
        pd=pointer(d)
        ps=pointer(s)
        pf=pointer(from)
        pt=pointer(to)
        pp=pointer(pos)
        pz=pointer(z)
        for i in 1:n
            j=unsafe_load(pf,i)
            checkbounds(s,j)
            v=unsafe_load(ps,j)
            k=unsafe_load(pt,i)
            checkbounds(d,k)
            unsafe_store!(pd,v,k)
            unsafe_store!(pz,P.firstlane(v),i)
            ok &= unsafe_load(pp,k)==i
            c,bad=S.reducepair(v,c,bad)
        end
    end
    (bad[1].value==0,bad[2].value==0,n-Int(c[1].value),n-Int(c[2].value),ok)
end
end
