include("loader.jl")

const DIAG = joinpath(pwd(),"diagnostics")
const FULL = joinpath(DIAG,"ft-paired-rhs-full")
parsefile(file) = Meta.parseall(read(file,String))
moddef(file,name) = only(x for x in parsefile(file).args if
    Meta.isexpr(x,:module) && x.args[2] == name)
method(mod,sig) = only(x for x in mod.args[end].args if Meta.isexpr(x,:function) && x.args[1] == sig)
clean(x) = x
clean(x::Expr) = Expr(x.head,(clean(a) for a in x.args if !(a isa LineNumberNode))...)

# Extract the exact measured Float64 specialization without its Val switch.
function specialize(x)
    x isa Expr || return x
    if Meta.isexpr(x,:call) && x.args[1] in (:prepare!,:seed) && last(x.args) in (:bitwise,:(::Val{true}))
        return Expr(:call,map(specialize,x.args[1:end-1])...)
    end
    return Expr(x.head,map(specialize,x.args)...)
end
live = clean(moddef(RhsIntegration.KERNEL,:PairedRhs)).args[end].args
measured = clean(parsefile(joinpath(FULL,"kernel.jl"))).args
timing = clean(moddef(joinpath(FULL,"timing.jl"),:TimedRhs)).args[end].args
guard = only(x for x in timing if Meta.isexpr(x,:macrocall) && x.args[end].args[1].args[1] === :eligible)
@assert guard in live
for binding in (:(const P = Main.PackedPair),:(const A = Main.AdaptiveFtran))
    @assert binding in measured && binding in live
end
defs = filter(x -> (Meta.isexpr(x,:function) || Meta.isexpr(x,:macrocall)) &&
              (x.head == :function || x.args[end].args[1] != :(seed(x,::Val{false}))),measured)
@assert length(defs) == 3
@assert all(x -> specialize(x) in live,defs)

# The fallback must restore the original paired kernel, including its guards.
module SparseElimination end
sparse = moddef(joinpath(DIAG,"ft-sparse-elimination-integrated/reproduce/sparse-elimination.jl"),:SparseElimination)
for name in (:replace_site,:replace_checked)
    fn = only(x for x in sparse.args[end].args if Meta.isexpr(x,:function) && x.args[1].args[1] == name)
    Core.eval(SparseElimination,fn)
end
pair = moddef(joinpath(DIAG,"ft-ftran-history-integrated/reproduce/paired.jl"),:PackedPair)
before = LowerIntegration.patch(method(pair,:(kernel!(mode,out,s,f,a,b,scratch))))
after = RhsIntegration.patch(deepcopy(before))
body = after.args[end].args
i = only(findall(x->Meta.isexpr(x,:if) && x.args[1] == :(Main.PairedRhs.eligible(mode,lower_data,a,b)),body))
@assert clean(body[i].args[2]) == clean(:(begin
    gx,gy,nx,ny = Main.PairedRhs.prepare!(lower_data,base,a,b)
end))
splice!(body,i:i,body[i].args[3].args)
@assert clean(before) == clean(after)

# Confirm insertion after the L patch and before installation on every entry.
fusion = moddef(joinpath(SwapBoundaryIntegration.PREVIOUS,"fusion.jl"),:PairedUpperFusion)
original = LowerIntegration.map_fusion(deepcopy(fusion))
updated = RhsIntegration.map_fusion(deepcopy(fusion))
steps = method(original,:(install!())).args[end].args
i = only(findall(==(:(Core.eval(P,kernel))),steps))
insert!(steps,i,:(kernel = Main.RhsIntegration.patch(kernel)))
@assert clean(original) == clean(updated)
for name in ("medium-prefix.jl","medium-worker.jl","direct-worker.jl","ft-monitor-worker.jl")
    entry = parsefile(joinpath(SwapBoundaryIntegration.PREVIOUS,name))
    map(RhsIntegration.entry,entry.args)
end
println("Verified measured Float64 preparation, eligibility, original fallback and insertion.")
