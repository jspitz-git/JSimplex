const DIAG = joinpath(pwd(),"diagnostics")
const MEASURED = joinpath(DIAG,"ft-paired-upper-adaptive-spans")
const SCREEN = joinpath(DIAG,"ft-paired-upper-contiguous-screen")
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

# Capture the three measured definitions before eval. Remove the timer calls
# and substitute the shared maintenance routine called by the timed wrapper.
const SOURCE = joinpath(SwapBoundaryIntegration.PREVIOUS,"fusion.jl")
module PairedFusionIntegration
const SOURCE = Main.SOURCE
end
module PairedUpperFusion end
base = moddef(SOURCE,:PairedUpperFusion)
Core.eval(PairedUpperFusion,method(base,:method))
const captured = Dict{Symbol,Expr}()
ENV["FT_CONTIGUOUS_FULL_ARM"]="candidate"
const CHECK = false
worker = moddef(joinpath(MEASURED,"worker.jl"),:AdaptiveWorker)
install = method(worker,:install!)
filter!(x -> !Meta.isexpr(x,:call) || x.args[1] != :(Base.include),install.args[end].args)
for name in (:finish,:method,:shifted)
    edit = SparseElimination.replace_checked
    global install = edit(install,:(Core.eval(fusion,$name)),:(Main.captured[$(QuoteNode(name))]=$name))
end
Core.eval(Main,install)
install!()
integrated = AdaptiveSpanIntegration.map_fusion(deepcopy(base))
function strip_timers(x)
    x == :(Main.ContiguousUpperProbe) && return :(Main.SpanOutput)
    x == :(Main.SpanController.prepare!(f,order,prefix)) &&
        return :(Main.SpanOutput.maintain!(Main.SpanOutput.META,f,order))
    x isa Expr || return x
    if Meta.isexpr(x,:(=)) && x.args[2] == :(time_ns()) ||
       Meta.isexpr(x,:call) && x.args[1] in (:(Main.ContiguousFullTiming.record!),:(Main.ContiguousFullTiming.finish!))
        return nothing
    end
    return Expr(x.head,map(strip_timers,x.args)...)
end
for (key,name) in ((:finish,:finish!),(:method,:fused!),(:shifted,:shifted))
    actual = clean(strip_timers(captured[key]))
    if name == :fused!
        body = actual.args[end].args
        emit = :(emit!(data,destinations,order,result,prefix+1,length(data)))
        @assert body[end-1:end] == [emit, :(return nothing)]
        @assert last(clean(method(base,:emit!)).args[end].args) == :(return nothing)
        splice!(body,length(body)-1:length(body),[:(return $emit)])
    end
    @assert actual == clean(method(integrated,name)) name
end
probe = moddef(joinpath(SCREEN,"probe.jl"),:ContiguousUpperProbe)
output = moddef(AdaptiveSpanIntegration.OUTPUT,:SpanOutput)
for name in (:maintain!,:scalar_output!,:span_output!)
    @assert clean(method(probe,name)) == clean(method(output,name)) name
end
for m in (probe,output)
    @assert :(const MIN_SPAN = 8) in m.args[end].args
end
measured = moddef(joinpath(MEASURED,"controller.jl"),:SpanController)
controller = moddef(AdaptiveSpanIntegration.OUTPUT,:SpanController)
for name in (:select!,:invalidate!)
    @assert clean(method(measured,name)) == clean(method(controller,name)) name
end
for path in ("medium-prefix.jl","medium-worker.jl","direct-worker.jl","ft-monitor-worker.jl")
    entry = Meta.parseall(read(joinpath(SwapBoundaryIntegration.PREVIOUS,path),String))
    map(AdaptiveSpanIntegration.entry,entry.args)
end
println("Integrated selection, publication hook, maintenance and paired output match the timed candidate.")
