include("loader.jl")
const D=joinpath(pwd(),"diagnostics")
include(joinpath(D,"ft-sparse-elimination-integrated/reproduce/sparse-elimination.jl"))
const S=SingleOutputIntegration
const R=joinpath(D,"ft-single-output-fusion-replay")
const T=joinpath(D,"ft-single-output-fusion-full")
const H=joinpath(D,"ft-ftran-history-integrated/reproduce/adaptive.jl")
clean(x)=x
clean(x::Expr)=Expr(x.head,(clean(a) for a in x.args if !(a isa LineNumberNode))...)
parsefile(path)=clean(Meta.parseall(read(path,String)))

measured=parsefile(joinpath(R,"kernel.jl"))
@assert measured.args[end].args[1].args[1]===:candidate!
measured.args[end].args[1].args[1]=:solve!
@assert measured==parsefile(joinpath(@__DIR__,"fusion.jl"))

# Exercise the exact measured insertion and remove only the two clock reads
# and prefix counters. Check that the nonphysical branch survives unchanged.
timed=only(x for x in Meta.parseall(read(joinpath(T,"timing.jl"),String)).args if Meta.isexpr(x,:module))
method(sig)=only(x for x in timed.args[end].args if Meta.isexpr(x,:function) && x.args[1]==sig)
module SingleTimed
const USE=true
end
Core.eval(SingleTimed,method(:(finish!(ex))))
Core.eval(SingleTimed,method(:(count_prefix(ex))))
counted=parsefile(joinpath(R,"kernel.jl")).args[end]
check=clean(SingleTimed.count_prefix(deepcopy(counted)))
body=check.args[end].args
deleteat!(body,only(findall(==(:(Main.SingleTimed.PREFIX[]=p)),body)))
loop=only(x for x in body if Meta.isexpr(x,:for))
guard=only(x for x in loop.args[end].args if Meta.isexpr(x,:if))
@assert popfirst!(guard.args[2].args)==:(Main.SingleTimed.PREFIX[]=0)
@assert check==counted

source=:(function _finish_triangular_forward!(destination,factor,prepared,n)
    Main.AdaptiveFtran.ENABLED || return _af_saved_finish!(destination,factor,prepared,n)
    if isnothing(order)
        original()
    else
        prepare()
        Main.AdaptiveFtran.upper!(factor.work,nothing,factor,af_columns,order,af_safe)
        for column in 1:n
            destination[factor.column_order[column]]=factor.work[order.order[column]]
        end
    end
    return destination
end)
instrumented=clean(SingleTimed.finish!(deepcopy(source)))
branch=only(x for x in instrumented.args[end].args if Meta.isexpr(x,:if)).args[end].args
@assert branch==[:(prepare()),:(local upper_start=time_ns()),
    :(Main.SingleTimed.candidate!(destination,factor.work,factor,af_columns,order,af_safe)),
    :(Main.SingleTimed.U_NS[]=Int(time_ns()-upper_start))]
for oracle in (false,true)
    expected=deepcopy(instrumented)
    path=only(x for x in expected.args[end].args if Meta.isexpr(x,:if)).args[end].args
    replace=oracle ? :(Main.SingleOutputIntegration.checked!) : :(Main.SingleOutputIntegration.solve!)
    path[3].args[1]=replace
    deleteat!(path,[2,4])
    @assert clean(S.patch(deepcopy(source),oracle))==expected
    @assert occursin("single_upper_stage_only",string(S.finish_loader(H,oracle)))
end
println("Verified fused single U, output, guards, measured insertion and saved fallback.")
