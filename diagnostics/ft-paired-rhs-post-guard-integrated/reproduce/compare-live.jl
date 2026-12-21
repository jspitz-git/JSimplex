include("loader.jl")

const DIAG = joinpath(pwd(),"diagnostics")
const FULL = joinpath(DIAG,"ft-paired-rhs-post-guard-full")
parsefile(file) = Meta.parseall(read(file,String))
moddef(file,name) = only(x for x in parsefile(file).args if
    Meta.isexpr(x,:module) && x.args[2] == name)
method(mod,sig) = only(x for x in mod.args[end].args if Meta.isexpr(x,:function) && x.args[1] == sig)
clean(x) = x
clean(x::Expr) = Expr(x.head,(clean(a) for a in x.args if !(a isa LineNumberNode))...)
# Reduce only the unused Val(true) benchmark branch and its dead guard.
function post(x)
    x isa Expr || return x
    if Meta.isexpr(x,:if) && x.args[1]===:stream
        return length(x.args)==3 ? post(x.args[3]) : Expr(:block)
    elseif Meta.isexpr(x,:block)
        out=Any[]
        for a in x.args
            a==:(invalid=false) && continue
            a==:(invalid && return F.fixed!(data,base,a,b)) && continue
            b=post(a)
            Meta.isexpr(b,:block) ? append!(out,b.args) : push!(out,b)
        end
        return Expr(:block,out...)
    end
    return Expr(x.head,map(post,x.args)...)
end
live=clean(moddef(PostGuardIntegration.KERNEL,:PairedRhsPostGuard))
measured=clean(parsefile(joinpath(FULL,"kernel.jl")))
for binding in (:(const S=Main.PairedRhsSimd),:(const P=Main.PackedPair),:(const F=Main.PairedRhsFixed))
    @assert binding in measured.args && binding in live.args[end].args
end
@assert method(live,:(sparse_input(a,b))) in measured.args
trial=only(x for x in measured.args if Meta.isexpr(x,:function) &&
           x.args[1]==:(sparse!(data,base,a,b,::Val{stream}) where stream))
@assert post(trial.args[end])==method(live,:(sparse!(data,base,a,b))).args[end]
timing=clean(moddef(joinpath(FULL,"timing.jl"),:TimedRhs))
timed=only(x.args[end] for x in timing.args[end].args if Meta.isexpr(x,:macrocall) &&
           x.args[end].args[1] == :(prepare!(data,base,a,b)))
@assert clean(:(if POST && F.ready(data,base,a,b)
    used=sparse_input(a,b)
    flags=used ? sparse!(data,base,a,b,Val(false)) : F.fixed!(data,base,a,b)
else
    flags=F.prepare!(data,base,a,b)
end)) in timed.args[end].args
@assert clean(:(@inline use_sparse(data,base,a,b)=F.ready(data,base,a,b) && sparse_input(a,b))) in live.args[end].args
@assert clean(:(@inline function prepare!(data,base,a,b)
    return use_sparse(data,base,a,b) ? sparse!(data,base,a,b) : F.prepare!(data,base,a,b)
end)) in live.args[end].args
# When the sample is dense, ready has already succeeded, so this is fixed!.
fixed=clean(moddef(FixedIntegration.KERNEL,:PairedRhsFixed))
@assert clean(:(@inline function prepare!(data,base,a,b)
    return ready(data,base,a,b) ? fixed!(data,base,a,b) : S.prepare!(data,base,a,b)
end)) in fixed.args[end].args

module SparseElimination end
sparse = moddef(joinpath(DIAG,"ft-sparse-elimination-integrated/reproduce/sparse-elimination.jl"),:SparseElimination)
for name in (:replace_site,:replace_checked)
    fn = only(x for x in sparse.args[end].args if Meta.isexpr(x,:function) && x.args[1].args[1] == name)
    Core.eval(SparseElimination,fn)
end
pair = moddef(joinpath(DIAG,"ft-ftran-history-integrated/reproduce/paired.jl"),:PackedPair)
before = LowerIntegration.patch(method(pair,:(kernel!(mode,out,s,f,a,b,scratch))))
baseline=FixedIntegration.patch(SimdIntegration.patch(RhsIntegration.patch(before)))
updated=PostGuardIntegration.patch(deepcopy(baseline))
restored=SparseElimination.replace_checked(updated,
    :(Main.PairedRhsPostGuard.prepare!(lower_data,base,a,b)),
    :(Main.PairedRhsFixed.prepare!(lower_data,base,a,b)))
@assert clean(baseline)==clean(restored)
# Confirm insertion after the fixed patch and before installation on every entry.
fusion = moddef(joinpath(SwapBoundaryIntegration.PREVIOUS,"fusion.jl"),:PairedUpperFusion)
original = FixedIntegration.map_fusion(deepcopy(fusion))
updated = PostGuardIntegration.map_fusion(deepcopy(fusion))
steps = method(original,:(install!())).args[end].args
i = only(findall(==(:(Core.eval(P,kernel))),steps))
insert!(steps,i,:(kernel = Main.PostGuardIntegration.patch(kernel)))
@assert clean(original) == clean(updated)
for name in ("medium-prefix.jl","medium-worker.jl","direct-worker.jl","ft-monitor-worker.jl")
    entry = parsefile(joinpath(SwapBoundaryIntegration.PREVIOUS,name))
    map(PostGuardIntegration.entry,entry.args)
end
println("Verified measured post_guard, shared bounds check, eligibility, original fallback and insertion.")
