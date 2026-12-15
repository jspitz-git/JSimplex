module ContiguousUpperWorker

const CURRENT = joinpath(pwd(),"diagnostics/ft-paired-upper-swap-boundary-integrated/reproduce")
const LIMIT = parse(Int,ENV["FT_CONTIGUOUS_LIMIT"])

function install!()
    Base.include(Main,joinpath(@__DIR__,"probe.jl"))
    Base.invokelatest() do
        fusion = Main.PairedUpperFusion
        source = Main.PairedFusionIntegration.SOURCE
        edit = Main.SparseElimination.replace_checked
        finish = fusion.method(source,:finish!)
        Core.eval(fusion,edit(finish,:(ready = K.prepare!(f,columns,order,data)),quote
            ready = K.prepare!(f,columns,order,data)
            Main.ContiguousUpperProbe.observe!(ready,mode,data,f,columns,order,sx,sy,audit)
        end))
        fusion_definition = only(x for x in Meta.parseall(read(source,String)).args if Meta.isexpr(x,:module))
        current_definition = Main.SwapBoundaryIntegration.map_fusion(fusion_definition)
        shifted = only(x for x in current_definition.args[end].args if Meta.isexpr(x,:macrocall) &&
            Meta.isexpr(x.args[end],:function) && x.args[end].args[1] == :(shifted(f,first)))
        pushfirst!(shifted.args[end].args[end].args,:(Main.ContiguousUpperProbe.published!(f,first)))
        Core.eval(fusion,shifted)
    end
    return nothing
end

function worker(ex)
    if Meta.isexpr(ex,:function) && ex.args[1] == :(main())
        if LIMIT > 0
            edit = Main.SparseElimination.replace_checked
            ex = edit(ex,:(options(typemax(Int))),:(options(Main.ContiguousUpperWorker.LIMIT)),3)
            ex = edit(ex,:(r.status == JS.OPTIMAL && d["original_primal_feasible"]),
                :(r.status == JS.ITERATION_LIMIT && r.statistics.iterations == Main.ContiguousUpperWorker.LIMIT))
            ex = edit(ex,:(cert[2] > 0 && cert[3] == 1 && ModeFailures[] == 0 &&
                           FactoryCounts[1] > 0 && !isnothing(LastType[])),
                :(ModeFailures[] == 0 && FactoryCounts[1] > 0 && !isnothing(LastType[])))
        end
        body = ex.args[end].args
        i = only(findall(==(:(fill!(FactoryCounts, 0))),body))
        insert!(body,i,:(Main.ContiguousUpperProbe.ACTIVE[]=true))
        i = findlast(==(:(persist(OUTPUT, d))),body)
        insert!(body,i,:(d["paired_upper_contiguous_screen"]=Main.ContiguousUpperProbe.report()))
    elseif Meta.isexpr(ex,:try) && occursin("invokelatest(main)",string(ex.args[1]))
        body = ex.args[1].args
        i = only(findall(==(:(Main.PairedFusionIntegration.install!())),body))
        insert!(body,i+1,:(Main.ContiguousUpperWorker.install!()))
    end
    return ex
end

function loader(ex)
    Meta.isexpr(ex,:module) && ex.args[2] === :SwapBoundaryIntegration || return ex
    method = only(x for x in ex.args[end].args if Meta.isexpr(x,:function) && x.args[1] == :(worker(ex)))
    body = method.args[end].args
    @assert last(body) == :(return ex)
    body[end] = :(return Main.ContiguousUpperWorker.worker(ex))
    return ex
end

end

Base.include(ContiguousUpperWorker.loader,Main,joinpath(ContiguousUpperWorker.CURRENT,"swap-boundary-loader.jl"))
previous = SwapBoundaryIntegration.PREVIOUS
Base.include(SwapBoundaryIntegration.entry,Main,joinpath(previous,"medium-worker.jl"))
