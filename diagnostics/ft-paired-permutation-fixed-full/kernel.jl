const S=Main.PairedRhsSimd
const P=Main.PackedPair
const A=Main.AdaptiveFtran
const F=Main.PairedRhsFixed
const R=Main.PairedPermutation
const ARMS=["reference","control","fixed","pair","same8","zero8"]
const U2=S.U2
@inline bits(x)=reinterpret(UInt64,x)

# Called only through the installed eligibility and alias guards.
@inline function indirect!(d,s,pd,ps,pf,pt,pp,pz,i)
    j=unsafe_load(pf,i)
    checkbounds(s,j)
    v=unsafe_load(ps,j)
    k=unsafe_load(pt,i)
    checkbounds(d,k)
    unsafe_store!(pd,v,k)
    unsafe_store!(pz,P.firstlane(v),i)
    v,unsafe_load(pp,k)==i
end

function fixed!(d,s,from,to,pos,z,::Val{W}) where W
    c=bad=S.Zero
    ok=true; n=length(d)
    GC.@preserve d s from to pos z begin
        pd=pointer(d);ps=pointer(s);pf=pointer(from)
        pt=pointer(to);pp=pointer(pos);pz=pointer(z)
        for i in 1:W:n-W+1
            Base.Cartesian.@nexprs 2 q -> if q<=W
                v_q,valid=indirect!(d,s,pd,ps,pf,pt,pp,pz,i+q-1)
                ok &= valid
            end
            Base.Cartesian.@nexprs 2 q -> if q<=W
                c,bad=S.reducepair(v_q,c,bad)
            end
        end
        for i in n-n%W+1:n
            v,valid=indirect!(d,s,pd,ps,pf,pt,pp,pz,i)
            ok &= valid
            c,bad=S.reducepair(v,c,bad)
        end
    end
    (bad[1].value==0,bad[2].value==0,n-Int(c[1].value),n-Int(c[2].value),ok)
end

# OR every discrepancy, including interior indices. No endpoint inference.
@inline function discrepancy(p,i,k,mask)
    u=unsafe_load(Ptr{U2}(p+8*(i-1)))
    expected=(VecElement(UInt64(k)),VecElement(UInt64(k+1)))
    Base.llvmcall("""
        %diff = xor <2 x i64> %0, %1
        %out = or <2 x i64> %diff, %2
        ret <2 x i64> %out
    """,U2,Tuple{U2,U2,U2},u,expected,mask)
end
@inline function matches(pf,pt,i,j,::Val{W}) where W
    mismatch=S.Zero
    Base.Cartesian.@nexprs 4 q -> if 2q<=W
        mismatch=discrepancy(pf,i+2q-2,j+2q-2,mismatch)
        mismatch=discrepancy(pt,i+2q-2,j+2q-2,mismatch)
    end
    (mismatch[1].value|mismatch[2].value)==0
end
@inline function pairfirst(v,w)
    Base.llvmcall("""
        %v = shufflevector <2 x double> %0, <2 x double> %1, <2 x i32> <i32 0, i32 2>
        ret <2 x double> %v
    """,P.Lane,Tuple{P.Lane,P.Lane},v,w)
end
function block!(d,s,from,to,pos,z,width::Val{W},::Val{zero}) where {W,zero}
    c=bad=mismatch=S.Zero
    zx=zy=UInt64(0)
    ok=true; n=length(d);count=n
    GC.@preserve d s from to pos z begin
        pd=pointer(d);ps=pointer(s);pf=pointer(from)
        pt=pointer(to);pp=pointer(pos);pz=pointer(z)
        for i in 1:W:n-W+1
            j=unsafe_load(pf,i)
            if 1<=j<=n-W+1 && matches(pf,pt,i,j,width)
                ax=ay=UInt64(0)
                Base.Cartesian.@nexprs 8 q -> if q<=W
                    v_q=unsafe_load(ps,j+q-1)
                    unsafe_store!(pd,v_q,j+q-1)
                    if zero
                        ax|=bits(P.firstlane(v_q))
                        ay|=bits(P.secondlane(v_q))
                    end
                end
                Base.Cartesian.@nexprs 4 q -> if 2q<=W
                    mismatch=discrepancy(pp,j+2q-2,i+2q-2,mismatch)
                    pair=pairfirst(v_{2q-1},v_{2q})
                    unsafe_store!(Ptr{P.Lane}(pz+8*(i+2q-3)),pair)
                end
                if zero && (ax|ay)<<1==0
                    zx|=ax;zy|=ay;count-=W
                else
                    Base.Cartesian.@nexprs 8 q -> if q<=W
                        c,bad=S.reducepair(v_q,c,bad)
                    end
                end
            else
                for l in i:i+W-1
                    v,valid=indirect!(d,s,pd,ps,pf,pt,pp,pz,l)
                    ok &= valid
                    c,bad=S.reducepair(v,c,bad)
                end
            end
        end
        for i in n-n%W+1:n
            v,valid=indirect!(d,s,pd,ps,pf,pt,pp,pz,i)
            ok &= valid
            c,bad=S.reducepair(v,c,bad)
        end
    end
    ok &= (mismatch[1].value|mismatch[2].value)==0
    ((bad[1].value|zx)==0,(bad[2].value|zy)==0,count-Int(c[1].value),count-Int(c[2].value),ok)
end
@inline function permute!(arm,d,s,from,to,pos,z)
    arm<=2 && return R.permute!(d,s,from,to,pos,z)
    arm==3 && return fixed!(d,s,from,to,pos,z,Val(1))
    arm==4 && return fixed!(d,s,from,to,pos,z,Val(2))
    arm==5 && return block!(d,s,from,to,pos,z,Val(8),Val(false))
    arm==6 && return block!(d,s,from,to,pos,z,Val(8),Val(true))
    error("Unknown arm")
end
