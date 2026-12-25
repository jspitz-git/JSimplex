const S=Main.PairedRhsSimd
const P=Main.PackedPair
const A=Main.AdaptiveFtran
const F=Main.PairedRhsFixed
const R=Main.PairedPermutation
const ARMS=["reference","control","zero8","reuse","reuse8","reuse16"]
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
    Base.Cartesian.@nexprs 8 q -> if 2q<=W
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
const Fixed=Main.PairedPermutationFixed
const LIMIT=1024
struct Pending
    targets::Vector{Int}
    values::Vector{P.Lane}
end
const pending=Base.OncePerTask(()->Pending(Vector{Int}(undef,LIMIT),Vector{P.Lane}(undef,LIMIT)))
@inline original!(d,s,from,to,pos,z)=(Fixed.permute!(d,s,from,to,pos,z),false)

# Only the privately owned pre-U scratch can become the U input.
# Don't touch it until all reads and inverse checks have succeeded.
@inline function stage!(d,s,pf,pt,pp,ps,pz,i,buf,m)
    j=unsafe_load(pf,i)
    checkbounds(s,j)
    v=unsafe_load(ps,j)
    k=unsafe_load(pt,i)
    checkbounds(d,k)
    unsafe_store!(pz,P.firstlane(v),i)
    if j!=k
        m+=1
        if m<=LIMIT
            @inbounds buf.targets[m]=k
            @inbounds buf.values[m]=v
        end
    end
    v,unsafe_load(pp,k)==i,m
end

function block!(d,s,from,to,pos,z,width::Val{W},::Val{reuse}) where {W,reuse}
    if reuse && (Base.mightalias(s,from) || Base.mightalias(s,to) || Base.mightalias(s,pos))
        return original!(d,s,from,to,pos,z)
    end
    buf=reuse ? pending() : nothing
    m=0
    c=bad=mismatch=S.Zero
    zx=zy=UInt64(0)
    ok=true; n=length(d);count=n
    GC.@preserve d s from to pos z begin
        pd=pointer(d);ps=pointer(s);pf=pointer(from)
        pt=pointer(to);pp=pointer(pos);pz=pointer(z)
        for i in 1:W:n-W+1
            j=W>1 ? unsafe_load(pf,i) : 0
            if W>1 && 1<=j<=n-W+1 && matches(pf,pt,i,j,width)
                ax=ay=UInt64(0)
                Base.Cartesian.@nexprs 16 q -> if q<=W
                    v_q=unsafe_load(ps,j+q-1)
                    reuse || unsafe_store!(pd,v_q,j+q-1)
                    ax|=bits(P.firstlane(v_q))
                    ay|=bits(P.secondlane(v_q))
                end
                Base.Cartesian.@nexprs 8 q -> if 2q<=W
                    mismatch=discrepancy(pp,j+2q-2,i+2q-2,mismatch)
                    pair=pairfirst(v_{2q-1},v_{2q})
                    unsafe_store!(Ptr{P.Lane}(pz+8*(i+2q-3)),pair)
                end
                if (ax|ay)<<1==0
                    zx|=ax;zy|=ay;count-=W
                else
                    Base.Cartesian.@nexprs 16 q -> if q<=W
                        c,bad=S.reducepair(v_q,c,bad)
                    end
                end
            else
                for l in i:i+W-1
                    if reuse
                        v,valid,m=stage!(d,s,pf,pt,pp,ps,pz,l,buf,m)
                        m>LIMIT && return original!(d,s,from,to,pos,z)
                    else
                        v,valid=indirect!(d,s,pd,ps,pf,pt,pp,pz,l)
                    end
                    ok &= valid
                    c,bad=S.reducepair(v,c,bad)
                end
            end
        end
        for i in n-n%W+1:n
            if reuse
                v,valid,m=stage!(d,s,pf,pt,pp,ps,pz,i,buf,m)
                m>LIMIT && return original!(d,s,from,to,pos,z)
            else
                v,valid=indirect!(d,s,pd,ps,pf,pt,pp,pz,i)
            end
            ok &= valid
            c,bad=S.reducepair(v,c,bad)
        end
    end
    ok &= (mismatch[1].value|mismatch[2].value)==0
    if reuse
        ok || return original!(d,s,from,to,pos,z)
        @inbounds for l in 1:m
            s[buf.targets[l]]=buf.values[l]
        end
    end
    ((bad[1].value|zx)==0,(bad[2].value|zy)==0,count-Int(c[1].value),count-Int(c[2].value),ok),reuse
end

@inline function permute!(arm,d,s,from,to,pos,z)
    arm<=2 && return original!(d,s,from,to,pos,z)
    arm==3 && return block!(d,s,from,to,pos,z,Val(8),Val(false))
    arm==4 && return block!(d,s,from,to,pos,z,Val(1),Val(true))
    arm==5 && return block!(d,s,from,to,pos,z,Val(8),Val(true))
    arm==6 && return block!(d,s,from,to,pos,z,Val(16),Val(true))
    error("Unknown arm")
end
