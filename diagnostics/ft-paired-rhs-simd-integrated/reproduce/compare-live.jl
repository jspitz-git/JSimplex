include("loader.jl")

const DIAG = joinpath(pwd(),"diagnostics")
const FULL = joinpath(DIAG,"ft-paired-rhs-simd-full")
parsefile(file) = Meta.parseall(read(file,String))
moddef(file,name) = only(x for x in parsefile(file).args if
    Meta.isexpr(x,:module) && x.args[2] == name)
method(mod,sig) = only(x for x in mod.args[end].args if Meta.isexpr(x,:function) && x.args[1] == sig)
clean(x) = x
clean(x::Expr) = Expr(x.head,(clean(a) for a in x.args if !(a isa LineNumberNode))...)
# Select the measured :merged case and remove only the unused scalar
# accumulators, the unused branches and the benchmark timers.
function merged(x)
    x isa Expr || return x
    if Meta.isexpr(x,:if) && x.args[1] in (:(kind===:basic),:(kind===:bounds))
        return length(x.args)==3 ? merged(x.args[3]) : Expr(:block)
    end
    if Meta.isexpr(x,:block)
        out=Any[]
        for a in x.args
            a in (:(nx=ny=0),:(gx=gy=true)) && continue
            b=merged(a)
            Meta.isexpr(b,:block) ? append!(out,b.args) : push!(out,b)
        end
        return Expr(:block,out...)
    end
    return Expr(x.head,map(merged,x.args)...)
end
live=clean(moddef(SimdIntegration.KERNEL,:PairedRhsSimd))
measured=clean(parsefile(joinpath(FULL,"kernel.jl")))
shared=filter(x->Meta.isexpr(x,:const) || Meta.isexpr(x,:macrocall) &&
    x.args[end].args[1].args[1] in (:reducepair,:ready,:checked,:readpair),measured.args)
@assert length(shared)==8 && all(x->x in live.args[end].args,shared)
trial=only(x for x in measured.args if Meta.isexpr(x,:function) && x.args[1].head==:where)
@assert trial.args[1]==:(pairs!(::Val{kind},data,base,a,b) where kind)
@assert merged(trial.args[end])==method(live,:(pairs!(data,base,a,b))).args[end]
timing=clean(moddef(joinpath(FULL,"timing.jl"),:TimedRhs))
timed=only(x.args[end] for x in timing.args[end].args if Meta.isexpr(x,:macrocall) &&
           x.args[end].args[1] == :(prepare!(data,base,a,b)))
@assert :(use_simd=SIMD && ready(data,base,a,b) && Sys.ARCH === :aarch64) in timed.args[end].args
@assert :(flags=use_simd ? pairs!(Val(:merged),data,base,a,b) : R.prepare!(data,base,a,b)) in timed.args[end].args
dispatch=clean(:(@inline function prepare!(data,base,a,b)
    use_simd=ready(data,base,a,b) && Sys.ARCH === :aarch64
    return use_simd ? pairs!(data,base,a,b) : R.prepare!(data,base,a,b)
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
scalar=RhsIntegration.patch(before)
updated=SimdIntegration.patch(deepcopy(scalar))
restored=SparseElimination.replace_checked(updated,
    :(Main.PairedRhsSimd.prepare!(lower_data,base,a,b)),
    :(Main.PairedRhs.prepare!(lower_data,base,a,b)))
@assert clean(scalar)==clean(restored)
# Confirm insertion after the scalar RHS patch and before installation on every entry.
fusion = moddef(joinpath(SwapBoundaryIntegration.PREVIOUS,"fusion.jl"),:PairedUpperFusion)
original = RhsIntegration.map_fusion(deepcopy(fusion))
updated = SimdIntegration.map_fusion(deepcopy(fusion))
steps = method(original,:(install!())).args[end].args
i = only(findall(==(:(Core.eval(P,kernel))),steps))
insert!(steps,i,:(kernel = Main.SimdIntegration.patch(kernel)))
@assert clean(original) == clean(updated)
for name in ("medium-prefix.jl","medium-worker.jl","direct-worker.jl","ft-monitor-worker.jl")
    entry = parsefile(joinpath(SwapBoundaryIntegration.PREVIOUS,name))
    map(SimdIntegration.entry,entry.args)
end
println("Verified measured SIMD and shared bounds check, eligibility, original fallback and insertion.")
