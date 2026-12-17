const DIAG = joinpath(pwd(),"diagnostics")
const MEASURED = joinpath(DIAG,"ft-paired-lower-full")
include("loader.jl")

moddef(file,name) = only(x for x in Meta.parseall(read(file,String)).args if
    Meta.isexpr(x,:module) && x.args[2] == name)
function method(mod,name)
    return only(x for x in mod.args[end].args if begin
        def = Meta.isexpr(x,:macrocall) ? x.args[end] : x
        Meta.isexpr(def,:function) && def.args[1].args[1] == name
    end)
end
clean(x) = x
function clean(x::Expr)
    args = [clean(a) for a in x.args if !(a isa LineNumberNode)]
    if x.head == :block
        body = Any[]
        for a in args
            if Meta.isexpr(a,:block)
                append!(body,a.args)
            elseif a !== nothing
                push!(body,a)
            end
        end
        return Expr(:block,body...)
    end
    return Expr(x.head,args...)
end

integrated = moddef(LowerIntegration.KERNEL,:PairedLower)
kernel = Meta.parseall(read(joinpath(MEASURED,"kernel.jl"),String))
measured = Expr(:module,true,:Measured,Expr(:block,kernel.args...))
for binding in (:(const P = Main.PackedPair),:(const A = Main.AdaptiveFtran))
    @assert binding in kernel.args && binding in integrated.args[end].args
end
for name in (:diagonal_only,:apply_column!)
    @assert clean(method(measured,name)) == clean(method(integrated,name))
end

# Only the benchmark writes the clock and statistics.
function untimed(x)
    x isa Expr || return x
    if Meta.isexpr(x,:(=)) && x.args[1] in (:start,:(idx.maxcols)) ||
       Meta.isexpr(x,:(+=)) && x.args[1] in (:(idx.fallback),:(idx.builds),:(idx.build_ns))
        return nothing
    end
    return Expr(x.head,map(untimed,x.args)...)
end
for name in (:indexed!,:rebuild!)
    @assert clean(untimed(method(measured,name))) == clean(method(integrated,name))
end

# Specialize the measured dispatcher to arm 8, adding the wrapper fallback
# and obtaining the index from the current task instead of the worker.
dispatch = only(x.args[end] for x in kernel.args if Meta.isexpr(x,:macrocall) &&
    Meta.isexpr(x.args[end],:function) && x.args[end].args[1].head == :where)
branch = only(x for x in dispatch.args[end].args if Meta.isexpr(x,:if))
@assert branch.args[1] == :(a<=2 || !ok || A.AUDIT || !(mode isa Val{false}) || !(data isa Vector{P.Lane}))
@assert clean(branch.args[2]) == clean(:(begin return P.lower!(mode,data,L,sx,sy) end))
@assert clean(branch.args[3].args[1]) == Expr(:block,:(a == 8))
@assert clean(branch.args[3].args[2]) == clean(:(begin return indexed!(idx,mode,data,L,sx,sy,f) end))
expected = :(@inline function solve!(mode,data,L,sx,sy,ok,f)
    if !ok || A.AUDIT || !SUPPORTED || !(mode isa Val{false}) || !(data isa Vector{P.Lane})
        return P.lower!(mode,data,L,sx,sy)
    end
    return indexed!(index(),mode,data,L,sx,sy,f)
end)
@assert clean(expected) == clean(method(integrated,:solve!))

module SparseElimination end
sparse = moddef(joinpath(DIAG,"ft-sparse-elimination-integrated/reproduce/sparse-elimination.jl"),:SparseElimination)
for name in (:replace_site,:replace_checked)
    Core.eval(SparseElimination,method(sparse,name))
end
base = moddef(joinpath(SwapBoundaryIntegration.PREVIOUS,"fusion.jl"),:PairedUpperFusion)
original = LookaheadIntegration.map_fusion(deepcopy(base))
live = LowerIntegration.map_fusion(deepcopy(base))
steps = method(original,:install!).args[end].args
i = only(findall(==(:(Core.eval(P,kernel))),steps))
insert!(steps,i,:(kernel = Main.LowerIntegration.patch(kernel)))
@assert clean(original) == clean(live)
pair = moddef(joinpath(DIAG,"ft-ftran-history-integrated/reproduce/paired.jl"),:PackedPair)
before = method(pair,:kernel!)
after = LowerIntegration.patch(deepcopy(before))
restored = SparseElimination.replace_checked(after,
    :(Main.PairedLower.solve!(mode,lower_data,base.lower,sx,sy,lower_ok,f)),
    :(lower!(mode,lower_data,base.lower,sx,sy)))
@assert clean(restored) == clean(before)
for path in ("medium-prefix.jl","medium-worker.jl","direct-worker.jl","ft-monitor-worker.jl")
    entry = Meta.parseall(read(joinpath(SwapBoundaryIntegration.PREVIOUS,path),String))
    map(LowerIntegration.entry,entry.args)
end
println("Integrated paired L matches measured index arithmetic, ordering and density guards.")
