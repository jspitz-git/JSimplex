# Show that the integrated kernel uses the measured body and that its call is
# the only change to the original packed solve.
include("paired-upper-diagonal.jl")

without_lines(x) = x
without_lines(x::Expr) = Expr(x.head, map(without_lines, filter(e -> !(e isa LineNumberNode), x.args))...)
module_body(path, name) = only(x for x in Meta.parseall(read(path,String)).args if
    Meta.isexpr(x,:module) && x.args[2]===name).args[end].args
method(body,name) = only(x for x in body if Meta.isexpr(x,:function) && x.args[1] == name)

root=pwd()
measured=module_body(joinpath(root,"diagnostics/ft-paired-upper-diagonal-screen/upper.jl"),:DiagonalScreen)
integrated=module_body(joinpath(@__DIR__,"kernel.jl"),:PairedUpperKernel)
fn(body,name)=only(x for x in body if x isa Expr && any(
    y->Meta.isexpr(y,:function) && y.args[1].args[1]===name,
    (x, x.args...)))
for name in (:physical!, :scatter_prefix!)
    @assert without_lines(fn(measured,name))==without_lines(fn(integrated,name))
end

path=joinpath(root,"diagnostics/ft-ftran-history-integrated/reproduce/paired.jl")
before=method(module_body(path,:PackedPair),:(kernel!(mode,out,s,f,a,b,scratch)))
after=PairedUpperDiagonal.kernel_definition(path)
i=:(Main.PairedUpperKernel.physical!(mode,upper_data,f.upper,columns,order,sx,sy))
o=:(upper!(mode,upper_data,f.upper,columns,order,sx,sy))
front=only(x for x in after.args[end].args if Meta.isexpr(x,:if) && x.args[1]==:(isnothing(order)))
idx=only(findall(==(i),front.args[end].args))
front.args[end].args[idx]=o
@assert without_lines(after)==without_lines(before)

live=module_body(joinpath(root,"diagnostics/ft-paired-upper-diagonal-full/worker.jl"),:PairedUpperLive)
timer=only(y for x in live if x isa Expr for y in (x,x.args...) if
    Meta.isexpr(y,:function) && y.args[1]==:(timed_upper!(mode,data,upper,columns,order,sx,sy)))
condition=only(x for x in timer.args[end].args if Meta.isexpr(x,:if) && x.args[1]===:PHYSICAL)
@assert without_lines(condition.args[2])==without_lines(quote
    Main.DiagonalScreen.physical!(mode,data,upper,columns,order,sx,sy)
end)
println("Integrated packed solve matches the measured numerical kernel and preserves the original surrounding code.")
