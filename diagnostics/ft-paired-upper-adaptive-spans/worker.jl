module AdaptiveWorker
const ROOT = joinpath(pwd(),"diagnostics")
const CURRENT = joinpath(ROOT,"ft-paired-upper-swap-boundary-integrated/reproduce")
const CHECK = get(ENV,"FT_SPAN_CHECK","0") == "1"
const FREE = get(ENV,"FT_SPAN_FREE","0") == "1"
@assert ENV["FT_CONTIGUOUS_FULL_ARM"] == "candidate"

function install!()
    Base.include(Main,joinpath(ROOT,"ft-paired-upper-contiguous-screen/probe.jl"))
    Base.include(Main,joinpath(ROOT,"ft-paired-upper-contiguous-full/timing.jl"))
    Base.include(Main,joinpath(@__DIR__,"adaptive.jl"))
    Base.include(Main,joinpath(@__DIR__,"controller.jl"))
    Base.invokelatest() do
        fusion = Main.PairedUpperFusion
        source = Main.PairedFusionIntegration.SOURCE
        edit = Main.SparseElimination.replace_checked
        finish = fusion.method(source,:finish!)
        finish = edit(finish,:(ready = K.prepare!(f,columns,order,data)),quote
            upper_started = time_ns()
            ready = K.prepare!(f,columns,order,data)
            upper_entered = time_ns()
        end)
        # Observe the existing certified prefix, including zero on the fallback.
        finish = edit(finish,:(prefix = ready && !audit ? PREFIX[] : 0),quote
            prefix = ready && !audit ? PREFIX[] : 0
            use_spans = Main.SpanController.select!(prefix)
        end)
        finish = edit(finish,:(return nothing),quote
            Main.ContiguousFullTiming.finish!(upper_started,upper_entered,ready,length(columns),prefix)
            return nothing
        end)
        call = :(fused!(mode,data,f.upper,columns,order,sx,sy,K.CACHE.diagonal,f.column_order,prefix,result))
        before = CHECK ? :(saved = Main.ContiguousFullTiming.smoke_input(data)) : nothing
        after = CHECK ? :(Main.SpanController.compare!(saved,mode,f,columns,order,sx,sy,result,use_spans)) : nothing
        finish = edit(finish,call,quote
            use_spans && Main.SpanController.prepare!(f,order,prefix)
            $before
            $call
            $after
        end)

        definition = only(x for x in Meta.parseall(read(source,String)).args if Meta.isexpr(x,:module))
        current = Main.SwapBoundaryIntegration.map_fusion(definition)
        shifted = only(x for x in current.args[end].args if Meta.isexpr(x,:macrocall) &&
            Meta.isexpr(x.args[end],:function) && x.args[end].args[1] == :(shifted(f,first)))
        pushfirst!(shifted.args[end].args[end].args,:(Main.SpanController.publish!(f,first)))
        Core.eval(fusion,shifted)

        method = fusion.method(source,:fused!)
        statements = method.args[end].args
        i = only(findall(x -> Meta.isexpr(x,:for) && x.args[1] == :(column = 1:prefix),statements))
        original = statements[i]
        statements[i] = quote
            division_started = time_ns()
            if Main.SpanController.WINDOW.enabled
                Main.ContiguousUpperProbe.span_output!(
                    data,destinations,order,cache,result,prefix,Main.ContiguousUpperProbe.META.spans)
            else
                $original
            end
            Main.ContiguousFullTiming.record!(Main.ContiguousFullTiming.DIVISION_OUTPUT_NS,division_started)
        end
        method = edit(method,:(return emit!(data,destinations,order,result,prefix+1,length(data))),quote
            output_started = time_ns()
            emit!(data,destinations,order,result,prefix+1,length(data))
            Main.ContiguousFullTiming.record!(Main.ContiguousFullTiming.REMAINING_OUTPUT_NS,output_started)
            return nothing
        end)
        Core.eval(fusion,method)
        Core.eval(fusion,finish)
    end
    return nothing
end

function worker(ex)
    if Meta.isexpr(ex,:function) && ex.args[1] == :(main())
        body = ex.args[end].args
        if FREE
            i = only(findall(==(:(problem = JS.read_mps(input))),body))
            body[i] = :(problem = JS.read_mps(input; format=:free))
        end
        i = only(findall(==(:(fill!(FactoryCounts, 0))),body))
        insert!(body,i,quote
            Main.SpanController.reset!()
            Main.ContiguousFullTiming.ACTIVE[]=true
        end)
        i = findlast(==(:(persist(OUTPUT, d))),body)
        insert!(body,i,quote
            d["paired_upper_contiguous_full"]=Main.ContiguousFullTiming.report()
            d["adaptive_spans"]=Main.SpanController.report()
        end)
    elseif Meta.isexpr(ex,:try) && occursin("invokelatest(main)",string(ex.args[1]))
        body = ex.args[1].args
        i = only(findall(==(:(Main.PairedFusionIntegration.install!())),body))
        insert!(body,i+1,:(Main.AdaptiveWorker.install!()))
    end
    return ex
end

function loader(ex)
    Meta.isexpr(ex,:module) && ex.args[2] === :SwapBoundaryIntegration || return ex
    method = only(x for x in ex.args[end].args if Meta.isexpr(x,:function) && x.args[1] == :(worker(ex)))
    body = method.args[end].args
    @assert last(body) == :(return ex)
    body[end] = :(return Main.AdaptiveWorker.worker(ex))
    return ex
end
end

Base.include(AdaptiveWorker.loader,Main,joinpath(AdaptiveWorker.CURRENT,"swap-boundary-loader.jl"))
previous = SwapBoundaryIntegration.PREVIOUS
Base.include(SwapBoundaryIntegration.entry,Main,joinpath(previous,"medium-worker.jl"))
