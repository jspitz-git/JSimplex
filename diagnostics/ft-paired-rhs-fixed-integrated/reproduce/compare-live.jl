include("loader.jl")

const DIAG = joinpath(pwd(),"diagnostics")
const FULL = joinpath(DIAG,"ft-paired-rhs-fixed-full")
parsefile(file) = Meta.parseall(read(file,String))
moddef(file,name) = only(x for x in parsefile(file).args if
    Meta.isexpr(x,:module) && x.args[2] == name)
method(mod,sig) = only(x for x in mod.args[end].args if Meta.isexpr(x,:function) && x.args[1] == sig)
clean(x) = x
clean(x::Expr) = Expr(x.head,(clean(a) for a in x.args if !(a isa LineNumberNode))...)
# Specialize the exact screened definition for Val(false). The other
# benchmark arm used Julia MemoryRef instead of pointers.
function pointers(x)
    x isa Expr || return x
    if Meta.isexpr(x,:if) && x.args[1] === :memory
        return pointers(x.args[3])
    elseif Meta.isexpr(x,:call) && x.args[1] === :handle
        @assert length(x.args)==3 && x.args[3] === :kind
        return Expr(:call,:pointer,x.args[2])
    elseif Meta.isexpr(x,:block)
        out=Any[]
        for a in x.args
            b=pointers(a)
            Meta.isexpr(b,:block) ? append!(out,b.args) : push!(out,b)
        end
        return Expr(:block,out...)
    end
    return Expr(x.head,map(pointers,x.args)...)
end
live=clean(moddef(FixedIntegration.KERNEL,:PairedRhsFixed))
measured=clean(parsefile(joinpath(FULL,"kernel.jl")))
shared=filter(x->(Meta.isexpr(x,:const) && x.args[1].args[1] in (:P,:S)) ||
    (Meta.isexpr(x,:macrocall) && x.args[end].args[1].args[1]===:flags),measured.args)
@assert length(shared)==3 && all(x->x in live.args[end].args,shared)
@assert clean(:(@inline handle(x,::Val{false})=pointer(x))) in measured.args
trial=only(x for x in measured.args if Meta.isexpr(x,:function) && x.args[1].head==:where &&
    x.args[1].args[1].args[1]===:fixed!)
@assert trial.args[1]==:(fixed!(data,base,a,b,kind::Val{memory}) where memory)
@assert pointers(trial.args[end])==method(live,:(fixed!(data,base,a,b))).args[end]
timing=clean(moddef(joinpath(FULL,"timing.jl"),:TimedRhs))
timed=only(x.args[end] for x in timing.args[end].args if Meta.isexpr(x,:macrocall) &&
           x.args[end].args[1] == :(prepare!(data,base,a,b)))
@assert :(use_fixed=FIXED && Sys.ARCH === :aarch64 && S.ready(data,base,a,b)) in timed.args[end].args
@assert :(flags=use_fixed ? fixed!(data,base,a,b,Val(false)) : S.prepare!(data,base,a,b)) in timed.args[end].args
@assert clean(:(@inline ready(data,base,a,b) = Sys.ARCH === :aarch64 && S.ready(data,base,a,b))) in live.args[end].args
dispatch=clean(:(@inline function prepare!(data,base,a,b)
    return ready(data,base,a,b) ? fixed!(data,base,a,b) : S.prepare!(data,base,a,b)
end))
@assert dispatch in live.args[end].args

module SparseElimination end
sparse = moddef(joinpath(DIAG,"ft-sparse-elimination-integrated/reproduce/sparse-elimination.jl"),:SparseElimination)
for name in (:replace_site,:replace_checked)
    fn = only(x for x in sparse.args[end].args if Meta.isexpr(x,:function) && x.args[1].args[1] == name)
    Core.eval(SparseElimination,fn)
end
pair = moddef(joinpath(DIAG,"ft-ftran-history-integrated/reproduce/paired.jl"),:PackedPair)
before = LowerIntegration.patch(method(pair,:(kernel!(mode,out,s,f,a,b,scratch))))
baseline=SimdIntegration.patch(RhsIntegration.patch(before))
updated=FixedIntegration.patch(deepcopy(baseline))
restored=SparseElimination.replace_checked(updated,
    :(Main.PairedRhsFixed.prepare!(lower_data,base,a,b)),
    :(Main.PairedRhsSimd.prepare!(lower_data,base,a,b)))
@assert clean(baseline)==clean(restored)
# Confirm insertion after the SIMD patch and before installation on every entry.
fusion = moddef(joinpath(SwapBoundaryIntegration.PREVIOUS,"fusion.jl"),:PairedUpperFusion)
original = SimdIntegration.map_fusion(deepcopy(fusion))
updated = FixedIntegration.map_fusion(deepcopy(fusion))
steps = method(original,:(install!())).args[end].args
i = only(findall(==(:(Core.eval(P,kernel))),steps))
insert!(steps,i,:(kernel = Main.FixedIntegration.patch(kernel)))
@assert clean(original) == clean(updated)
for name in ("medium-prefix.jl","medium-worker.jl","direct-worker.jl","ft-monitor-worker.jl")
    entry = parsefile(joinpath(SwapBoundaryIntegration.PREVIOUS,name))
    map(FixedIntegration.entry,entry.args)
end
println("Verified measured fixed pointers, shared bounds check, eligibility, original fallback and insertion.")
