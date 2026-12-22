# Time the exact original and integrated permutation fragments, including
# the saved spike and all guards, alternating which is first in each pair.
include("reproduce/fixtures.jl")

function sample!(fn,d,s,cache,order,e,expected,spike,flags)
    start=time_ns()
    got=fn(Val(false),d,s,cache,order,e)
    elapsed=Int(time_ns()-start)
    @assert got[1:4]===flags[1:4] && bits_equal(d,expected) && bits_equal(e.spike,spike)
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
    order=(;order=to,positions=invperm(to))
    d=Vector{P.Lane}(undef,n)
    expected=similar(d)
    e=entry_for(n)
    ref=entry_for(n)
    for density in (0.001,1.0)
        s=[P.pack(rand(rng)<density ? randn(rng) : 0.,
                  rand(rng)<density ? randn(rng) : -0.) for _ in 1:n]
        flags=P.original_permutation!(Val(false),expected,s,cache,order,ref)
        @assert P.integrated_permutation!(Val(false),d,s,cache,order,e)[5]
        for fn in (P.original_permutation!,P.integrated_permutation!)
            sample!(fn,d,s,cache,order,e,expected,ref.spike,flags)
        end
        bytes=(@allocated(P.original_permutation!(Val(false),d,s,cache,order,e)),
               @allocated(P.integrated_permutation!(Val(false),d,s,cache,order,e)))
        @assert bytes==(0,0)
        elapsed=zeros(Int,2,2)
        for rep in 1:64, direction in (isodd(rep) ? (1,2) : (2,1))
            for arm in (direction==1 ? (1,2) : (2,1))
                elapsed[arm,direction]+=arm==1 ?
                    sample!(P.original_permutation!,d,s,cache,order,e,expected,ref.spike,flags) :
                    sample!(P.integrated_permutation!,d,s,cache,order,e,expected,ref.spike,flags)
            end
        end
        println("rows=",n," density=",density," bytes=",bytes,
                " us_reference=",elapsed[1,:]./64000," us_fused=",elapsed[2,:]./64000)
    end
end
measure()
