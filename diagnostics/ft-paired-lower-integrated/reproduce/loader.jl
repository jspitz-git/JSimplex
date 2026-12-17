include(joinpath(pwd(),"diagnostics/ft-paired-upper-lookahead-integrated/reproduce/loader.jl"))

module LowerIntegration
const Previous = Main.LookaheadIntegration
const KERNEL = joinpath(@__DIR__,"lower.jl")

# Only the dedicated medium prefix worker replays the original solve.
const CHECKS = Ref(0)
function checked!(mode,data,L,sx,sy,ok,f)
    expected = copy(data)
    Main.PackedPair.lower!(mode,expected,L,sx,sy)
    Main.PairedLower.solve!(mode,data,L,sx,sy,ok,f)
    @assert reinterpret(UInt64,expected) == reinterpret(UInt64,data)
    if Main.PairedFusionPrefix.ACTIVE[]
        @assert Main.PairedLower.index().proof === Main.AdaptiveFtran.PROOFS[f]
        CHECKS[] += 1
    end
    return nothing
end

function patch(kernel)
    replacement = isdefined(Main,:PairedFusionPrefix) ?
        :(Main.LowerIntegration.checked!(mode,lower_data,base.lower,sx,sy,lower_ok,f)) :
        :(Main.PairedLower.solve!(mode,lower_data,base.lower,sx,sy,lower_ok,f))
    return Main.SparseElimination.replace_checked(kernel,
        :(lower!(mode,lower_data,base.lower,sx,sy)), replacement)
end

function map_fusion(ex)
    Meta.isexpr(ex,:module) && ex.args[2] === :PairedUpperFusion || return ex
    body = Previous.map_fusion(ex).args[end].args
    install = only(x for x in body if Meta.isexpr(x,:function) && x.args[1] == :(install!()))
    steps = install.args[end].args
    i = only(findall(==(:(Core.eval(P,kernel))),steps))
    insert!(steps,i,:(kernel = Main.LowerIntegration.patch(kernel)))
    return ex
end

function worker(ex)
    ex = Previous.worker(ex)
    if Meta.isexpr(ex,:function) && ex.args[1] == :(main())
        body = ex.args[end].args
        i = findlast(==(:(persist(OUTPUT, d))),body)
        insert!(body,i,quote
            d["paired_lower_index"] = Main.PairedFusionIntegration.INSTALLED[] && Main.PairedLower.SUPPORTED
            d["paired_lower_checks"] = Main.LowerIntegration.CHECKS[]
        end)
    end
    return ex
end

function map_loader(ex)
    Meta.isexpr(ex,:module) && ex.args[2] === :PairedFusionIntegration || return ex
    body = Previous.map_loader(ex).args[end].args
    method(sig) = only(x for x in body if Meta.isexpr(x,:function) && x.args[1] == sig).args[end].args
    install = method(:(install!()))
    i = only(findall(==(:(Base.include(Main.LookaheadIntegration.map_fusion, Main, SOURCE))),install))
    install[i] = :(Base.include(Main.LowerIntegration.map_fusion, Main, SOURCE))
    insert!(install,i,:(Base.include(Main, Main.LowerIntegration.KERNEL)))
    steps = method(:(worker(ex)))
    @assert last(steps) == :(return Main.LookaheadIntegration.worker(ex))
    steps[end] = :(return Main.LowerIntegration.worker(ex))
    return ex
end

function entry(ex)
    if ex == :(include("fusion-loader.jl"))
        path = joinpath(Main.SwapBoundaryIntegration.PREVIOUS,"fusion-loader.jl")
        return :(Base.include(Main.LowerIntegration.map_loader, Main, $path))
    end
    return Previous.entry(ex)
end
end
