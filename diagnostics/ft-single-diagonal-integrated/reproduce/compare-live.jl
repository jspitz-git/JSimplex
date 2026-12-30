include("loader.jl")
const D=joinpath(pwd(),"diagnostics")
include(joinpath(D,"ft-sparse-elimination-integrated/reproduce/sparse-elimination.jl"))
const S=SingleDiagonalIntegration
const R=joinpath(D,"ft-single-diagonal-replay")
const T=joinpath(D,"ft-single-diagonal-full")
const H=joinpath(D,"ft-ftran-history-integrated/reproduce/adaptive.jl")
clean(x)=x
clean(x::Expr)=Expr(x.head,(clean(a) for a in x.args if !(a isa LineNumberNode))...)
parsefile(path)=clean(Meta.parseall(read(path,String)))

# The only difference between the two numerical kernels is the function name.
measured=parsefile(joinpath(R,"kernel.jl"))
@assert measured.args[end].args[1].args[1]===:candidate!
measured.args[end].args[1].args[1]=:solve!
@assert measured==parsefile(joinpath(@__DIR__,"diagonal.jl"))

# Exercise both source transforms on the same definition. Strip timing only.
timed=only(x for x in parsefile(joinpath(T,"timing.jl")).args if Meta.isexpr(x,:module))
method(sig)=only(x for x in timed.args[end].args if Meta.isexpr(x,:function) && x.args[1]==sig)
module SingleTimed
const USE=true
end
Core.eval(SingleTimed,method(:(finish!(ex))))
Core.eval(SingleTimed,method(:(count_prefix(ex))))
counted=parsefile(joinpath(R,"kernel.jl")).args[end]
check=deepcopy(counted)
SingleTimed.count_prefix(check)
deleteat!(check.args[end].args,only(findall(==(:(PREFIX[]=p)),check.args[end].args)))
@assert check==counted

source=:(function _finish_triangular_forward!(destination,factor,prepared,n)
    Main.AdaptiveFtran.upper!(factor.work,nothing,factor,af_columns,order,af_safe)
end)
instrumented=clean(SingleTimed.finish!(deepcopy(source))).args[end].args[end]
@assert instrumented.args==[:(local upper_start=time_ns()),
    :(Main.SingleTimed.candidate!(factor.work,factor,af_columns,order,af_safe)),
    :(Main.SingleTimed.U_NS[]=Int(time_ns()-upper_start))]
@assert S.patch(deepcopy(source),false).args[end].args[end]==
    :(Main.SingleDiagonalIntegration.solve!(factor.work,factor,af_columns,order,af_safe))
@assert S.patch(deepcopy(source),true).args[end].args[end]==
    :(Main.SingleDiagonalIntegration.checked!(factor.work,factor,af_columns,order,af_safe))
@assert occursin("single_upper_stage_only",string(S.finish_loader(H,false)))
println("Single diagonal kernel, original fallback, measured insertion and live dispatch match.")
