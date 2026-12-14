module SwapBoundaryFullWorker

const LIMIT = parse(Int,ENV["FT_SWAP_FULL_LIMIT"])

function map_fusion(ex)
    Meta.isexpr(ex,:module) && ex.args[2] === :PairedUpperFusion || return ex
    body = ex.args[end].args
    edit = Main.SparseElimination.replace_checked
    arm = ENV["FT_SWAP_FULL_ARM"]
    @assert arm in ("reference","candidate")
    if arm == "candidate"
        i = only(findall(x -> Meta.isexpr(x,:macrocall) && Meta.isexpr(x.args[end],:function) &&
            x.args[end].args[1] == :(shifted(f,first)),body))
        body[i] = edit(body[i],:(update.pivot == first && isempty(update.swapped_rows)),
            :(update.pivot == first))
    end

    i = only(findall(x -> Meta.isexpr(x,:function) && x.args[1] == :(finish!(mode,data,f,columns,order,sx,sy,out,s,audit)),body))
    finish = edit(body[i],:(ready = K.prepare!(f,columns,order,data)),quote
        start = time_ns()
        ready = K.prepare!(f,columns,order,data)
        entered = time_ns()
    end)
    body[i] = edit(finish,:(return nothing),quote
        Main.SwapBoundaryTiming.observe!(start,entered,ready,length(columns),prefix)
        return nothing
    end)

    i = only(findall(x -> Meta.isexpr(x,:function) && x.args[1] == :(install!()),body))
    install = edit(body[i],:(Core.eval(K,publish)),
        :(Core.eval(K,Main.SwapBoundaryTiming.publication(publish,:SUPPORT_NS))))
    body[i] = edit(install,:(Core.eval(Main.DiagonalSuffixCache,updated)),
        :(Core.eval(Main.DiagonalSuffixCache,Main.SwapBoundaryTiming.publication(updated,:SUFFIX_NS))))
    return ex
end

function map_loader(ex)
    Meta.isexpr(ex,:module) && ex.args[2] === :PairedFusionIntegration || return ex
    methods = ex.args[end].args
    install = only(x for x in methods if Meta.isexpr(x,:function) && x.args[1] == :(install!()))
    body = install.args[end].args
    i = only(findall(==(:(Base.include(Main, SOURCE))),body))
    body[i] = :(Base.include(Main.SwapBoundaryFullWorker.map_fusion,Main,SOURCE))
    insert!(body,i+1,:(Base.include(Main,$(joinpath(@__DIR__,"timing.jl")))))

    method = only(x for x in methods if Meta.isexpr(x,:function) && x.args[1] == :(worker(ex)))
    body = method.args[end].args
    @assert last(body) == :(return ex)
    body[end] = :(return Main.SwapBoundaryFullWorker.worker(ex))
    return ex
end

function worker(ex)
    if Meta.isexpr(ex,:function) && ex.args[1] == :(main())
        if LIMIT>0
            edit = Main.SparseElimination.replace_checked
            ex = edit(ex,:(options(typemax(Int))),:(options(Main.SwapBoundaryFullWorker.LIMIT)),3)
            ex = edit(ex,:(r.status == JS.OPTIMAL && d["original_primal_feasible"]),
                :(r.status == JS.ITERATION_LIMIT && r.statistics.iterations == Main.SwapBoundaryFullWorker.LIMIT))
            ex = edit(ex,:(cert[2] > 0 && cert[3] == 1 && ModeFailures[] == 0 &&
                           FactoryCounts[1] > 0 && !isnothing(LastType[])),
                :(ModeFailures[] == 0 && FactoryCounts[1] > 0 && !isnothing(LastType[])))
        end
        body = ex.args[end].args
        i = only(findall(==(:(fill!(FactoryCounts, 0))),body))
        insert!(body,i,:(Main.SwapBoundaryTiming.ACTIVE[]=true))
        i = findlast(==(:(persist(OUTPUT, d))),body)
        insert!(body,i,:(d["paired_upper_swap_boundary_full"]=Main.SwapBoundaryTiming.report()))
    end
    return ex
end

end

suite = joinpath(pwd(),"diagnostics/ft-paired-upper-rotation-boundary-integrated/reproduce")
Base.include(SwapBoundaryFullWorker.map_loader,Main,joinpath(suite,"fusion-loader.jl"))
Base.include(PairedFusionIntegration.entry,Main,joinpath(PairedFusionIntegration.PREVIOUS,"medium-worker.jl"))
