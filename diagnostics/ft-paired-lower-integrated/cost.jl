# Standalone work and allocation check. Factor construction, validation,
# copying inputs and compilation are outside all steady-state timings.
using SparseArrays
module JS end
const HIST = joinpath(pwd(),"diagnostics/ft-ftran-history-integrated/reproduce")
include(joinpath(HIST,"stages.jl"))
Core.eval(Main,only(x for x in Meta.parseall(read(joinpath(HIST,"adaptive.jl"),String)).args
    if Meta.isexpr(x,:module) && x.args[2] == :AdaptiveFtran))
include(joinpath(HIST,"paired.jl"))
include(joinpath(@__DIR__,"reproduce/lower.jl"))
const P = PackedPair
const A = AdaptiveFtran
mutable struct Factor
    base::NamedTuple
    work::Vector{Float64}
end

function sample!(::Val{use_index},data,L,f,seed,count) where use_index
    total = UInt64(0)
    for i in 1:count
        copyto!(data,seed)
        start = time_ns()
        if use_index
            PairedLower.solve!(Val(false),data,L,false,false,true,f)
        else
            P.lower!(Val(false),data,L,false,false)
        end
        total += time_ns()-start
    end
    return total/count
end

function check(n,step)
    js = collect(1:step:n-1)
    L = sparse([collect(1:n); js .+ 1], [collect(1:n); js],
               [ones(n); fill(-0.5,length(js))],n,n)
    f = Factor((;lower=L),zeros(n))
    @assert A.lower_ok(f)
    seed = [P.pack(Float64(i),-0.125*i) for i in 1:n]
    ref = similar(seed)
    trial = similar(seed)
    sample!(Val(false),ref,L,f,seed,4)
    sample!(Val(true),trial,L,f,seed,4)
    @assert reinterpret(UInt64,ref) == reinterpret(UInt64,trial)
    idx = PairedLower.index()
    indexed = idx.proof === A.PROOFS[f]
    @assert indexed == (step > 1)
    println("n=",n," active=",length(js)," indexed=",indexed," capacity_bytes=",sizeof(idx.cols.ref.mem))
    for arm in (Val(false),Val(true),Val(true),Val(false))
        data = arm == Val(true) ? trial : ref
        result = @timed sample!(arm,data,L,f,seed,128)
        @assert result.bytes == 0
        println(arm," ns/call=",result.value," bytes/128=",result.bytes)
    end
end
check(343462,313)
check(343462,1)
