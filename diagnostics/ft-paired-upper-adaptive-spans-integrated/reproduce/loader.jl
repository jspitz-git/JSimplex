include(joinpath(pwd(),"diagnostics/ft-paired-upper-swap-boundary-integrated/reproduce/swap-boundary-loader.jl"))

module AdaptiveSpanIntegration
const Previous = Main.SwapBoundaryIntegration
const OUTPUT = joinpath(@__DIR__,"output.jl")

# Observe once per paired solve, including zero on the audit and fallback routes.
function map_finish(finish)
    edit = Main.SparseElimination.replace_checked
    finish = edit(finish, :(prefix = ready && !audit ? PREFIX[] : 0), quote
        prefix = ready && !audit ? PREFIX[] : 0
        use_spans = Main.SpanController.select!(prefix)
    end)
    call = :(fused!(mode,data,f.upper,columns,order,sx,sy,K.CACHE.diagonal,f.column_order,prefix,result))
    return edit(finish,call,quote
        use_spans && Main.SpanOutput.maintain!(Main.SpanOutput.META,f,order)
        $call
    end)
end

function map_fusion(ex)
    Meta.isexpr(ex,:module) && ex.args[2] === :PairedUpperFusion || return ex
    body = Previous.map_fusion(ex).args[end].args
    shifted = only(x for x in body if Meta.isexpr(x,:macrocall) &&
        Meta.isexpr(x.args[end],:function) && x.args[end].args[1] == :(shifted(f,first)))
    pushfirst!(shifted.args[end].args[end].args, :(Main.SpanController.publish!(f,first)))
    methods(name) = only(findall(x -> Meta.isexpr(x,:function) && x.args[1].args[1] === name,body))
    i = methods(:finish!)
    body[i] = map_finish(body[i])
    statements = body[methods(:fused!)].args[end].args
    j = only(findall(x -> Meta.isexpr(x,:for) && x.args[1] == :(column = 1:prefix),statements))
    original = statements[j]
    statements[j] = quote
        if Main.SpanController.WINDOW.enabled
            Main.SpanOutput.span_output!(
                data,destinations,order,cache,result,prefix,Main.SpanOutput.META.spans)
        else
            $original
        end
    end
    return ex
end

function worker(ex)
    ex = Previous.worker(ex)
    if Meta.isexpr(ex,:function) && ex.args[1] == :(main())
        body = ex.args[end].args
        i = only(findall(==(:(fill!(FactoryCounts, 0))),body))
        insert!(body,i,:(Main.PairedFusionIntegration.INSTALLED[] && Main.SpanController.reset!()))
        i = findlast(==(:(persist(OUTPUT, d))),body)
        insert!(body,i,quote
            if Main.PairedFusionIntegration.INSTALLED[]
                d["adaptive_spans"] = Main.SpanController.report()
            end
        end)
    end
    return ex
end

function map_loader(ex)
    Meta.isexpr(ex,:module) && ex.args[2] === :PairedFusionIntegration || return ex
    body = Previous.map_loader(ex).args[end].args
    method(sig) = only(x for x in body if Meta.isexpr(x,:function) && x.args[1] == sig).args[end].args
    install = method(:(install!()))
    i = only(findall(==(:(Base.include(Main.SwapBoundaryIntegration.map_fusion, Main, SOURCE))),install))
    install[i] = :(Base.include(Main.AdaptiveSpanIntegration.map_fusion, Main, SOURCE))
    insert!(install,i+1,:(Base.include(Main, Main.AdaptiveSpanIntegration.OUTPUT)))
    steps = method(:(worker(ex)))
    @assert last(steps) == :(return Main.SwapBoundaryIntegration.worker(ex))
    steps[end] = :(return Main.AdaptiveSpanIntegration.worker(ex))
    return ex
end

function entry(ex)
    if ex == :(include("fusion-loader.jl"))
        path = joinpath(Previous.PREVIOUS,"fusion-loader.jl")
        return :(Base.include(Main.AdaptiveSpanIntegration.map_loader, Main, $path))
    elseif Meta.isexpr(ex,:module) && ex.args[2] === :PairedFusionPrefix
        # The existing live oracle reconstructs finish! from the original source.
        # Apply the same switch here before the oracle wraps the call.
        method = only(x for x in ex.args[end].args if Meta.isexpr(x,:function) && x.args[1] == :(install_oracle!()))
        steps = only(x for x in method.args[end].args if Meta.isexpr(x,:do)).args[end].args[end].args
        i = only(findall(==(:(finish = fusion.method(Main.PairedFusionIntegration.SOURCE,:finish!))),steps))
        insert!(steps,i+1,:(finish = Main.AdaptiveSpanIntegration.map_finish(finish)))
    end
    return ex
end
end
