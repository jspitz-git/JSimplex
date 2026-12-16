include(joinpath(pwd(),"diagnostics/ft-paired-upper-tail-integrated/reproduce/loader.jl"))

module LookaheadIntegration
const Previous = Main.TailIntegration
const KERNEL = joinpath(@__DIR__,"lookahead.jl")

function map_fusion(ex)
    Meta.isexpr(ex,:module) && ex.args[2] === :PairedUpperFusion || return ex
    body = Previous.map_fusion(ex).args[end].args
    fused = only(x for x in body if Meta.isexpr(x,:function) && x.args[1].args[1] === :fused!)
    statements = fused.args[end].args
    original = :(Main.PairedUpperTail.tail!(data,mode,upper,columns,order,sx,sy,prefix))
    i = only(findall(==(original),statements))
    statements[i] = :(Main.PairedUpperLookahead.tail!(data,mode,upper,columns,order,sx,sy,prefix))
    return ex
end

function worker(ex)
    ex = Previous.worker(ex)
    if Meta.isexpr(ex,:function) && ex.args[1] == :(main())
        body = ex.args[end].args
        i = findlast(==(:(persist(OUTPUT, d))),body)
        insert!(body,i,:(d["paired_upper_lookahead"] = Main.PairedFusionIntegration.INSTALLED[]))
    end
    return ex
end

function map_loader(ex)
    Meta.isexpr(ex,:module) && ex.args[2] === :PairedFusionIntegration || return ex
    body = Previous.map_loader(ex).args[end].args
    method(sig) = only(x for x in body if Meta.isexpr(x,:function) && x.args[1] == sig).args[end].args
    install = method(:(install!()))
    i = only(findall(==(:(Base.include(Main.TailIntegration.map_fusion, Main, SOURCE))),install))
    install[i] = :(Base.include(Main.LookaheadIntegration.map_fusion, Main, SOURCE))
    insert!(install,i,:(Base.include(Main, Main.LookaheadIntegration.KERNEL)))
    steps = method(:(worker(ex)))
    @assert last(steps) == :(return Main.TailIntegration.worker(ex))
    steps[end] = :(return Main.LookaheadIntegration.worker(ex))
    return ex
end

function entry(ex)
    if ex == :(include("fusion-loader.jl"))
        path = joinpath(Main.SwapBoundaryIntegration.PREVIOUS,"fusion-loader.jl")
        return :(Base.include(Main.LookaheadIntegration.map_loader, Main, $path))
    end
    return Previous.entry(ex)
end
end
