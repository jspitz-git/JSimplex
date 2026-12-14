# Capture the installed definitions from the measured and integrated loaders.
const DIAGNOSTICS = joinpath(pwd(), "diagnostics")
const SUITE = joinpath(DIAGNOSTICS, "ft-paired-upper-rotation-boundary-integrated")
const SCREEN = joinpath(DIAGNOSTICS, "ft-paired-upper-rotation-boundary-screen")
const MEASURED = joinpath(DIAGNOSTICS, "ft-paired-upper-rotation-boundary-full")
const SUFFIX = joinpath(DIAGNOSTICS, "ft-paired-upper-singleton-suffix-integrated", "reproduce")
const SINGLETON = joinpath(DIAGNOSTICS, "ft-paired-upper-singleton-cache-integrated", "reproduce")
const TRANSFORMS = Dict{Tuple{Module,Symbol},Expr}()

module JS end
module PackedPair end
module PairedUpperKernel end
module BoundaryProbe
check_fixtures!() = 48
end

function definitions(path)
    mod = only(x for x in Meta.parseall(read(path,String)).args if Meta.isexpr(x,:module))
    return mod.args[end].args
end

function method(path,name)
    body = definitions(path)
    return only(y for x in body if x isa Expr for y in (x,x.args...) if
        (Meta.isexpr(y,:function) || Meta.isexpr(y,:(=))) &&
        Meta.isexpr(y.args[1],:call) && y.args[1].args[1] === name)
end

function capture!(mod,definition)
    TRANSFORMS[(mod,definition.args[1].args[1])] = definition
    return nothing
end

function intercept_eval(ex)
    ex isa Expr || return ex
    head = Meta.isexpr(ex,:call) && ex.args[1] == :(Core.eval) ? :(Main.capture!) : nothing
    args = map(intercept_eval,ex.args)
    head === nothing || (args[1] = head)
    return Expr(ex.head,args...)
end

function spy(ex)
    Meta.isexpr(ex,:module) || return ex
    body = ex.args[end].args
    i = only(findall(x -> Meta.isexpr(x,:function) && x.args[1] == :(install!()),body))
    body[i] = intercept_eval(body[i])
    return ex
end

include(joinpath(DIAGNOSTICS,"ft-paired-upper-diagonal-integrated","reproduce","paired-upper-diagonal.jl"))
include(joinpath(SINGLETON,"cache.jl"))
include(joinpath(SINGLETON,"singleton-cache.jl"))
include(joinpath(SUFFIX,"suffix-loader.jl"))
include(joinpath(SUFFIX,"suffix-cache.jl"))
module SparseElimination end
sparse = joinpath(DIAGNOSTICS,"ft-sparse-elimination-integrated","reproduce","sparse-elimination.jl")
for name in (:replace_site,:replace_checked)
    Core.eval(SparseElimination,method(sparse,name))
end
DiagonalSuffixIntegration.INSTALLED[] = true

function keep(x)
    x isa LineNumberNode && return false
    x isa Expr || return true
    if Meta.isexpr(x,:(=)) || Meta.isexpr(x,:(+=))
        x.args[1] in (:start,:entered,:checks,:(CUT[])) && return false
    elseif Meta.isexpr(x,:if) || Meta.isexpr(x,:&&)
        x.args[1] in (:(ACTIVE[]),:(B.ACTIVE[]),:(Main.PairedUpperBoundary.ACTIVE[])) && return false
    end
    return true
end

const ALIASES = Dict(
    :(Main.PairedUpperBoundary) => :(Main.PairedUpperFusion),
    :(Main.BoundaryFullTiming) => :(Main.PairedUpperFusion),
    :(B.PREFIX) => :PREFIX,
    :(M.Output) => :Output,
    :(M.fused!) => :fused!,
    :(V.step!) => :step!,
    :(CANDIDATE && ready && !audit) => :(ready && !audit),
)

function numerical(x)
    x isa Expr || return x
    haskey(ALIASES,x) && return ALIASES[x]
    if Meta.isexpr(x,:(=)) && x.args[1] == :(PREFIX[]) && Meta.isexpr(x.args[2],:(=))
        @assert x.args[2].args[1] == :(CUT[])
        return :(PREFIX[] = $(numerical(x.args[2].args[2])))
    end
    args = map(numerical,filter(keep,x.args))
    if Meta.isexpr(x,:call) && args[1] in (:publish_prefix!,:(Main.PairedUpperFusion.publish_prefix!)) &&
       length(args) == 6 && args[3] === :first
        deleteat!(args,3)
    end
    return Expr(x.head,args...)
end

const IMPLEMENTATION = joinpath(SUITE,"reproduce","fusion.jl")
@assert isfile(IMPLEMENTATION) "The integrated prototype needs the maintained division and output fusion"
ENV["FT_BOUNDARY_FULL_ARM"] = "fused"
include(joinpath(DIAGNOSTICS,"ft-paired-upper-traversal-screen","traversal.jl"))
include(joinpath(DIAGNOSTICS,"ft-paired-upper-materialization-screen","materialize.jl"))
Base.include(spy,Main,joinpath(SCREEN,"boundary.jl"))
Base.include(spy,Main,joinpath(MEASURED,"timing.jl"))
BoundaryFullTiming.install!()
measured = copy(TRANSFORMS)
empty!(TRANSFORMS)

Base.include(spy,Main,IMPLEMENTATION)
PairedUpperFusion.install!()
@assert keys(measured) == keys(TRANSFORMS)
for (key,definition) in measured
    @assert numerical(definition) == numerical(TRANSFORMS[key]) key
end

for name in (:extend,:rebuild_prefix!,:rebuild!,:shifted,:trim,:publish_prefix!)
    @assert numerical(method(joinpath(SCREEN,"boundary.jl"),name)) == numerical(method(IMPLEMENTATION,name)) name
end
@assert numerical(method(joinpath(MEASURED,"timing.jl"),:finish!)) == numerical(method(IMPLEMENTATION,:finish!))
materialize = joinpath(DIAGNOSTICS,"ft-paired-upper-materialization-screen","materialize.jl")
traversal = joinpath(DIAGNOSTICS,"ft-paired-upper-traversal-screen","traversal.jl")
for (path,names) in ((materialize,(:store!,:emit!,:fused!)), (traversal,(:singleton!,:step!)))
    for name in names
        @assert numerical(method(path,name)) == numerical(method(IMPLEMENTATION,name)) name
    end
end
println("Integrated boundary, output fusion and original safeguards match the measured transforms.")
