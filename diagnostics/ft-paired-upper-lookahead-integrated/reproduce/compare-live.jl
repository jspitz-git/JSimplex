const DIAG = joinpath(pwd(),"diagnostics")
const MEASURED = joinpath(DIAG,"ft-paired-upper-lookahead-full")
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

module SparseElimination end
sparse = moddef(joinpath(DIAG,"ft-sparse-elimination-integrated/reproduce/sparse-elimination.jl"),:SparseElimination)
for name in (:replace_site,:replace_checked)
    Core.eval(SparseElimination,method(sparse,name))
end

# Capture the actual methods installed by the full benchmark at LIMIT=0.
const SOURCE = joinpath(SwapBoundaryIntegration.PREVIOUS,"fusion.jl")
module PairedFusionIntegration
const SOURCE = Main.SOURCE
end
module PairedUpperFusion end
const captured = Expr[]
const LIMIT = 0
const ARM = "prefetch16_four"
install = method(moddef(joinpath(MEASURED,"worker.jl"),:TailWorker),:install!)
filter!(x -> !Meta.isexpr(x,:call) || x.args[1] != :(Base.include),install.args[end].args)
function intercept(x)
    x isa Expr || return x
    if Meta.isexpr(x,:call) && x.args[1] == :(Core.eval)
        return :(push!(Main.captured,$(x.args[3])))
    end
    return Expr(x.head,map(intercept,x.args)...)
end
Core.eval(Main,intercept(install))
install!()
@assert length(captured) == 3
function untimed(x)
    x isa Expr || return x
    if Meta.isexpr(x,:(=)) && x.args[2] == :(time_ns()) ||
       Meta.isexpr(x,:call) && x.args[1] in (:(Main.TailWorker.add!),:(Main.TailWorker.finish!))
        return nothing
    end
    if x == :(Main.TailProbe.trial!(Val(3),Val(16),data,mode,upper,columns,order,sx,sy,prefix))
        return :(Main.PairedUpperLookahead.tail!(data,mode,upper,columns,order,sx,sy,prefix))
    end
    return Expr(x.head,map(untimed,x.args)...)
end
base = moddef(SOURCE,:PairedUpperFusion)
live = LookaheadIntegration.map_fusion(deepcopy(base))
for (timed,name) in zip(captured,(:shifted,:fused!,:finish!))
    @assert clean(untimed(timed)) == clean(method(live,name)) name
end

# Check the measured arm after fixing the variant and lookahead distance.
integrated = moddef(LookaheadIntegration.KERNEL,:PairedUpperLookahead)
kernel = Meta.parseall(read(joinpath(MEASURED,"kernel.jl"),String))
measured = Expr(:module,true,:Measured,Expr(:block,kernel.args...))
for binding in (:(const P = Main.PackedPair),:(const O = Main.PairedUpperKernel))
    @assert binding in kernel.args && binding in integrated.args[end].args
end
for name in (:hint,:pair!)
    @assert clean(method(measured,name)) == clean(method(integrated,name))
end
scatter = only(x.args[end] for x in kernel.args if Meta.isexpr(x,:macrocall) &&
    Meta.isexpr(x.args[end],:function) && x.args[end].args[1] ==
    :(scatter!(::Val{variant},mode,data,ids,coeff,n,values,group) where variant))
bounds = only(x for x in scatter.args[end].args if Meta.isexpr(x,:macrocall))
@assert bounds.args[1] == Symbol("@inbounds")
branch = bounds.args[end].args[3].args[3]
@assert Meta.isexpr(branch,:elseif) && clean(branch.args[1]) == Expr(:block,:(variant == 3))
expected = deepcopy(scatter)
expected.args[1] = :(scatter!(mode,data,ids,coeff,n,values,group))
only(x for x in expected.args[end].args if Meta.isexpr(x,:macrocall)).args[end] = branch.args[2]
@assert clean(Expr(:macrocall,Symbol("@inline"),expected)) == clean(method(integrated,:scatter!))
tail = only(x for x in kernel.args if Meta.isexpr(x,:function) && x.args[1] ==
    :(trial!(variant,::Val{distance},data,mode,upper,columns,order,sx,sy,prefix) where distance))
@assert method(integrated,:tail!).args[1] == :(tail!(data,mode,upper,columns,order,sx,sy,prefix))
function specialize(x)
    x === :distance && return 16
    x isa Expr || return x
    # Eliminate even the lookahead array accesses where hint() is a no-op.
    if x == :(distance > 0 && slot > prefix + distance)
        return :(Sys.WORD_SIZE == 64 && Sys.ARCH === :aarch64 && slot > prefix + 16)
    end
    if Meta.isexpr(x,:call) && x.args[1] === :scatter!
        @assert x.args[2] === :variant
        return Expr(:call,:scatter!,x.args[3:end]...)
    end
    return Expr(x.head,map(specialize,x.args)...)
end
@assert clean(specialize(tail.args[end])) == clean(method(integrated,:tail!).args[end])
for path in ("medium-prefix.jl","medium-worker.jl","direct-worker.jl","ft-monitor-worker.jl")
    entry = Meta.parseall(read(joinpath(SwapBoundaryIntegration.PREVIOUS,path),String))
    map(LookaheadIntegration.entry,entry.args)
end
println("Integrated paired U tail and surrounding methods match prefetch16_four without instrumentation.")
