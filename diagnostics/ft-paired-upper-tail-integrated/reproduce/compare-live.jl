const DIAG = joinpath(pwd(),"diagnostics")
const MEASURED = joinpath(DIAG,"ft-paired-upper-tail-full")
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
const ARM = "direct_unroll"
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
    if x == :(Main.TailProbe.tail!(Val(5),data,mode,upper,columns,order,sx,sy,cache,prefix))
        return :(Main.PairedUpperTail.tail!(data,mode,upper,columns,order,sx,sy,prefix))
    end
    return Expr(x.head,map(untimed,x.args)...)
end
base = moddef(SOURCE,:PairedUpperFusion)
live = TailIntegration.map_fusion(deepcopy(base))
for (timed,name) in zip(captured,(:shifted,:fused!,:finish!))
    @assert clean(untimed(timed)) == clean(method(live,name)) name
end

# Specialize the measured kernel to arm 5. Drop only the statically dead
# singleton lookup, other scatter alternatives and experiment arguments.
integrated = moddef(TailIntegration.KERNEL,:PairedUpperTail)
kernel = Meta.parseall(read(joinpath(MEASURED,"kernel.jl"),String))
for binding in (:(const P = Main.PackedPair),:(const O = Main.PairedUpperKernel))
    @assert binding in kernel.args && binding in integrated.args[end].args
end
scatter = only(x.args[end] for x in kernel.args if Meta.isexpr(x,:macrocall))
@assert scatter.args[1] == :(scatter!(arm::Val{a},mode,data,ids,coeff,n,values,group::Val{g}) where {a,g})
@assert method(integrated,:scatter!).args[end].args[1] == :(scatter!(mode,data,ids,coeff,n,values,group))
branch = only(x for x in scatter.args[end].args if Meta.isexpr(x,:if))
@assert branch.args[1] == :(a == 5 || a == 8 || (a == 9 && g == 4))
@assert clean(Expr(:block,branch.args[2],:(return nothing))) ==
        clean(method(integrated,:scatter!).args[end].args[end])
tail = only(x for x in kernel.args if Meta.isexpr(x,:function) && Meta.isexpr(x.args[1],:where))
@assert tail.args[1] == :(tail!(arm::Val{a},data,mode,upper,columns,order,sx,sy,cache,prefix) where a)
@assert method(integrated,:tail!).args[1] == :(tail!(data,mode,upper,columns,order,sx,sy,prefix))
function specialize(x)
    x isa Expr || return x
    if Meta.isexpr(x,:if) && x.args[1] == :(a == 3 || a == 6 || a == 8)
        @assert length(x.args)==2
        return nothing
    end
    if Meta.isexpr(x,:call) && x.args[1] === :scatter!
        @assert x.args[2] === :arm
        return Expr(:call,:scatter!,x.args[3:end]...)
    end
    return Expr(x.head,map(specialize,x.args)...)
end
@assert clean(specialize(tail.args[end])) == clean(method(integrated,:tail!).args[end])
for path in ("medium-prefix.jl","medium-worker.jl","direct-worker.jl","ft-monitor-worker.jl")
    entry = Meta.parseall(read(joinpath(SwapBoundaryIntegration.PREVIOUS,path),String))
    map(TailIntegration.entry,entry.args)
end
println("Integrated paired U tail and surrounding methods match direct_unroll without instrumentation.")
