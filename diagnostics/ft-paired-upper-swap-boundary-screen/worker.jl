module SwapBoundaryWorker

const LIMIT = parse(Int,ENV["FT_SWAP_BOUNDARY_LIMIT"])

function original_shift(ex)
    ex = deepcopy(ex)
    ex.args[1].args[1] = :reference_shift
    return Main.SparseElimination.replace_checked(ex,:(prefix = PREFIX[]),
        :(prefix = Main.SwapBoundaryProbe.REFERENCE[]))
end

function map_fusion(ex)
    Meta.isexpr(ex,:module) && ex.args[2] === :PairedUpperFusion || return ex
    body = ex.args[end].args
    edit = Main.SparseElimination.replace_checked
    i = only(findall(x -> Meta.isexpr(x,:macrocall) && Meta.isexpr(x.args[end],:function) &&
        x.args[end].args[1] == :(shifted(f,first)),body))
    original = body[i]
    reference = deepcopy(original)
    reference.args[end] = original_shift(reference.args[end])
    insert!(body,i+1,reference)
    body[i] = edit(original,:(update.pivot == first && isempty(update.swapped_rows)),
        :(update.pivot == first))

    i = only(findall(x -> Meta.isexpr(x,:function) && x.args[1] == :(rebuild!(diag,upper,columns,order)),body))
    body[i] = edit(body[i],:(PREFIX[] = rebuild_prefix!(diag,upper,columns,order)),quote
        PREFIX[] = rebuild_prefix!(diag,upper,columns,order)
        Main.SwapBoundaryProbe.REFERENCE[] = PREFIX[]
    end)
    i = only(findall(x -> Meta.isexpr(x,:function) && x.args[1] == :(finish!(mode,data,f,columns,order,sx,sy,out,s,audit)),body))
    body[i] = edit(body[i],:(ready = K.prepare!(f,columns,order,data)),quote
        ready = K.prepare!(f,columns,order,data)
        Main.SwapBoundaryProbe.observe!(ready,mode,data,f,columns,order,sx,sy,audit)
    end)
    i = only(findall(x -> Meta.isexpr(x,:function) && x.args[1] == :(install!()),body))
    install = edit(body[i],:(Core.eval(K,publish)),
        :(Core.eval(K,Main.SwapBoundaryProbe.publication(publish))))
    body[i] = edit(install,:(Core.eval(Main.DiagonalSuffixCache,updated)),
        :(Core.eval(Main.DiagonalSuffixCache,Main.SwapBoundaryProbe.publication(updated))))
    return ex
end

function map_loader(ex)
    Meta.isexpr(ex,:module) && ex.args[2] === :PairedFusionIntegration || return ex
    methods = ex.args[end].args
    install = only(x for x in methods if Meta.isexpr(x,:function) && x.args[1] == :(install!()))
    body = install.args[end].args
    i = only(findall(==(:(Base.include(Main, SOURCE))),body))
    body[i] = :(Base.include(Main.SwapBoundaryWorker.map_fusion,Main,SOURCE))
    insert!(body,i+1,:(Base.include(Main,$(joinpath(@__DIR__,"probe.jl")))))

    method = only(x for x in methods if Meta.isexpr(x,:function) && x.args[1] == :(worker(ex)))
    body = method.args[end].args
    @assert last(body) == :(return ex)
    body[end] = :(return Main.SwapBoundaryWorker.worker(ex))
    return ex
end

function worker(ex)
    if Meta.isexpr(ex,:function) && ex.args[1] == :(main())
        edit = Main.SparseElimination.replace_checked
        ex = edit(ex,:(options(typemax(Int))),:(options(Main.SwapBoundaryWorker.LIMIT)),3)
        ex = edit(ex,:(r.status == JS.OPTIMAL && d["original_primal_feasible"]),
            :(r.status == JS.ITERATION_LIMIT && r.statistics.iterations == Main.SwapBoundaryWorker.LIMIT))
        ex = edit(ex,:(cert[2] > 0 && cert[3] == 1 && ModeFailures[] == 0 &&
                       FactoryCounts[1] > 0 && !isnothing(LastType[])),
            :(ModeFailures[] == 0 && FactoryCounts[1] > 0 && !isnothing(LastType[])))
        body = ex.args[end].args
        i = only(findall(==(:(fill!(FactoryCounts, 0))),body))
        insert!(body,i,:(Main.SwapBoundaryProbe.ACTIVE[]=true))
        i = findlast(==(:(persist(OUTPUT, d))),body)
        insert!(body,i,:(d["paired_upper_swap_boundary"]=Main.SwapBoundaryProbe.report()))
    end
    return ex
end

end

suite = joinpath(pwd(),"diagnostics/ft-paired-upper-rotation-boundary-integrated/reproduce")
Base.include(SwapBoundaryWorker.map_loader,Main,joinpath(suite,"fusion-loader.jl"))
Base.include(PairedFusionIntegration.entry,Main,joinpath(PairedFusionIntegration.PREVIOUS,"medium-worker.jl"))
