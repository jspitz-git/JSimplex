# Compare the guarded fragments with identical L inputs. Restoring the
# input, checking the result and compiling the code are outside the timer.
include("reproduce/fixtures.jl")

function sample!(fn::F,d,s,src,cache,order,e,expected,spike,flags,reuse) where F
    copyto!(s,src)
    start=time_ns()
    got=fn(Val(false),d,s,cache,order,e)
    elapsed=Int(time_ns()-start)
    out=fn===P.fixed_permutation! ? d : got[6]
    @assert (out===s)==(fn===P.reuse8_permutation! && reuse)
    @assert got[1:5]===flags && bits_equal(out,expected) && bits_equal(e.spike,spike)
    elapsed
end
function measure()
    @assert FAST
    rng=Xoshiro(240)
    n=343462
    from=collect(1:n)
    for k in 1:120
        i,j=rand(rng,1:n,2)
        from[i],from[j]=from[j],from[i]
    end
    to=copy(from)
    for k in 1:60
        i,j=rand(rng,1:n,2)
        to[i],to[j]=to[j],to[i]
    end
    cache=(;order=from)
    d=Vector{P.Lane}(undef,n)
    s=similar(d)
    expected=similar(d)
    e=entry_for(n)
    ref=entry_for(n)
    for (density,target) in ((0.001,to),(1.0,to),(0.001,circshift(from,1)))
        order=(;order=target,positions=invperm(target))
        changes=count(i->from[i]!=target[i],eachindex(from))
        reuse=changes<=Main.PairedPermutationReuse8.LIMIT
        src=[P.pack(rand(rng)<density ? randn(rng) : 0.,
                    rand(rng)<density ? randn(rng) : -0.) for _ in 1:n]
        flags=P.fixed_permutation!(Val(false),expected,src,cache,order,ref)
        @assert flags[5]
        for fn in (P.fixed_permutation!,P.reuse8_permutation!)
            sample!(fn,d,s,src,cache,order,e,expected,ref.spike,flags,reuse)
        end
        copyto!(s,src)
        bytes=(@allocated(P.fixed_permutation!(Val(false),d,s,cache,order,e)),
               @allocated(P.reuse8_permutation!(Val(false),d,s,cache,order,e)))
        @assert bytes==(0,0)
        elapsed=zeros(Int,2,2)
        for rep in 1:64, direction in (isodd(rep) ? (1,2) : (2,1))
            for arm in (direction==1 ? (1,2) : (2,1))
                elapsed[arm,direction]+=arm==1 ?
                    sample!(P.fixed_permutation!,d,s,src,cache,order,e,expected,ref.spike,flags,reuse) :
                    sample!(P.reuse8_permutation!,d,s,src,cache,order,e,expected,ref.spike,flags,reuse)
            end
        end
        println("rows=",n," density=",density," changes=",changes," reuse=",reuse," bytes=",bytes,
                " us_fixed=",elapsed[1,:]./64000," us_reuse8=",elapsed[2,:]./64000)
    end
end
measure()
