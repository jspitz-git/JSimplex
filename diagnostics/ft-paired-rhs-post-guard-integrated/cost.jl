# Standalone timing on identical sparse and dense inputs after compilation.
include("reproduce/fixtures.jl")

function sample!(kernel,out,base,a,b,ref,flags)
    t=time_ns()
    got=kernel(out,base,a,b)
    elapsed=Int(time_ns()-t)
    @assert got===flags && reinterpret(UInt64,out)==reinterpret(UInt64,ref)
    elapsed
end

function measure()
    rng=Xoshiro(240)
    n=343462
    v=Vector{P.Lane}(undef,n)
    ref=similar(v)
    order=collect(1:n)
    idx=randperm(rng,n)[1:n÷6]
    order[idx]=shuffle(rng,idx)
    base=(;row_order=order,scaling=rand(rng,n).+0.5,divide_scaling=false)
    @assert Sys.ARCH === :aarch64
    for density in (0.001,1.0)
        a=zeros(n)
        b=fill(-0.,n)
        for x in (a,b),i in eachindex(x)
            rand(rng)<density && (x[i]=randn(rng))
        end
        @assert PairedRhsFixed.ready(v,base,a,b)
        @assert Guard.use_sparse(v,base,a,b)==(density<1)
        flags=PairedRhsFixed.prepare!(ref,base,a,b)
        sample!(PairedRhsFixed.prepare!,v,base,a,b,ref,flags)
        sample!(Guard.prepare!,v,base,a,b,ref,flags)
        bytes=(@allocated(PairedRhsFixed.prepare!(v,base,a,b)),@allocated(Guard.prepare!(v,base,a,b)))
        @assert bytes==(0,0)
        elapsed=zeros(Int,2,2)
        for rep in 1:64, direction in (isodd(rep) ? (1,2) : (2,1))
            for arm in (direction==1 ? (1,2) : (2,1))
                elapsed[arm,direction]+=arm==1 ?
                    sample!(PairedRhsFixed.prepare!,v,base,a,b,ref,flags) :
                    sample!(Guard.prepare!,v,base,a,b,ref,flags)
            end
        end
        println("rows=",n," density=",density," bytes=",bytes,
                " us_reference=",elapsed[1,:]./64000," us_post_guard=",elapsed[2,:]./64000)
    end
end
measure()
