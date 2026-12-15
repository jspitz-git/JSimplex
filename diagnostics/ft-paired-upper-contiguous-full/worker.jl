module ContiguousFullWorker

const CURRENT = joinpath(pwd(),"diagnostics/ft-paired-upper-swap-boundary-integrated/reproduce")
const SCREEN = joinpath(pwd(),"diagnostics/ft-paired-upper-contiguous-screen")
const LIMIT = parse(Int,ENV["FT_CONTIGUOUS_FULL_LIMIT"])
const CANDIDATE = ENV["FT_CONTIGUOUS_FULL_ARM"] == "candidate"
@assert ENV["FT_CONTIGUOUS_FULL_ARM"] in ("reference","candidate")

function install!()
    Base.include(Main,joinpath(SCREEN,"probe.jl"))
    Base.include(Main,joinpath(@__DIR__,"timing.jl"))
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
        finish = edit(finish,:(return nothing),quote
            Main.ContiguousFullTiming.finish!(upper_started,upper_entered,ready,length(columns),prefix)
            return nothing
        end)
        if CANDIDATE
            call = :(fused!(mode,data,f.upper,columns,order,sx,sy,K.CACHE.diagonal,f.column_order,prefix,result))
            statements = quote
                Main.ContiguousFullTiming.prepare_spans!(f,order)
                $call
            end
            if LIMIT > 0
                body = statements.args
                index = only(findall(==(call),body))
                insert!(body,index,:(smoke_data = Main.ContiguousFullTiming.smoke_input(data)))
                push!(body,:(Main.ContiguousFullTiming.smoke_check!(smoke_data,mode,f,columns,order,sx,sy,result)))
            end
            finish = edit(finish,call,statements)

            fusion_definition = only(x for x in Meta.parseall(read(source,String)).args if Meta.isexpr(x,:module))
            current_definition = Main.SwapBoundaryIntegration.map_fusion(fusion_definition)
            shifted = only(x for x in current_definition.args[end].args if Meta.isexpr(x,:macrocall) &&
                Meta.isexpr(x.args[end],:function) && x.args[end].args[1] == :(shifted(f,first)))
            pushfirst!(shifted.args[end].args[end].args,:(Main.ContiguousFullTiming.published!(f,first)))
            Core.eval(fusion,shifted)
        end
        Core.eval(fusion,finish)

        method = fusion.method(source,:fused!)
        statements = method.args[end].args
        index = only(findall(x -> Meta.isexpr(x,:for) && x.args[1] == :(column = 1:prefix),statements))
        if CANDIDATE
            statements[index] = :(Main.ContiguousUpperProbe.span_output!(
                data,destinations,order,cache,result,prefix,Main.ContiguousUpperProbe.META.spans))
        end
        insert!(statements,index,:(division_started = time_ns()))
        insert!(statements,index+2,:(Main.ContiguousFullTiming.record!(
            Main.ContiguousFullTiming.DIVISION_OUTPUT_NS,division_started)))
        method = edit(method,:(return emit!(data,destinations,order,result,prefix+1,length(data))),quote
            output_started = time_ns()
            emit!(data,destinations,order,result,prefix+1,length(data))
            Main.ContiguousFullTiming.record!(Main.ContiguousFullTiming.REMAINING_OUTPUT_NS,output_started)
            return nothing
        end)
        Core.eval(fusion,method)
    end
    return nothing
end

function worker(ex)
    if Meta.isexpr(ex,:function) && ex.args[1] == :(main())
        if LIMIT > 0
            edit = Main.SparseElimination.replace_checked
            ex = edit(ex,:(options(typemax(Int))),:(options(Main.ContiguousFullWorker.LIMIT)),3)
            ex = edit(ex,:(r.status == JS.OPTIMAL && d["original_primal_feasible"]),
                :(r.status == JS.ITERATION_LIMIT && r.statistics.iterations == Main.ContiguousFullWorker.LIMIT))
            ex = edit(ex,:(cert[2] > 0 && cert[3] == 1 && ModeFailures[] == 0 &&
                           FactoryCounts[1] > 0 && !isnothing(LastType[])),
                :(ModeFailures[] == 0 && FactoryCounts[1] > 0 && !isnothing(LastType[])))
        end
        body = ex.args[end].args
        i = only(findall(==(:(fill!(FactoryCounts, 0))),body))
        insert!(body,i,:(Main.ContiguousFullTiming.ACTIVE[]=true))
        i = findlast(==(:(persist(OUTPUT, d))),body)
        insert!(body,i,:(d["paired_upper_contiguous_full"]=Main.ContiguousFullTiming.report()))
    elseif Meta.isexpr(ex,:try) && occursin("invokelatest(main)",string(ex.args[1]))
        body = ex.args[1].args
        i = only(findall(==(:(Main.PairedFusionIntegration.install!())),body))
        insert!(body,i+1,:(Main.ContiguousFullWorker.install!()))
    end
    return ex
end

function loader(ex)
    Meta.isexpr(ex,:module) && ex.args[2] === :SwapBoundaryIntegration || return ex
    method = only(x for x in ex.args[end].args if Meta.isexpr(x,:function) && x.args[1] == :(worker(ex)))
    body = method.args[end].args
    @assert last(body) == :(return ex)
    body[end] = :(return Main.ContiguousFullWorker.worker(ex))
    return ex
end

end

Base.include(ContiguousFullWorker.loader,Main,joinpath(ContiguousFullWorker.CURRENT,"swap-boundary-loader.jl"))
previous = SwapBoundaryIntegration.PREVIOUS
Base.include(SwapBoundaryIntegration.entry,Main,joinpath(previous,"medium-worker.jl"))
