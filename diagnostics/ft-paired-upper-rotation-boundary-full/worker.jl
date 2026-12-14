module BoundaryFullWorker

const LIMIT = parse(Int,ENV["FT_BOUNDARY_FULL_LIMIT"])

function map_boundary(ex)
    Meta.isexpr(ex,:module) && ex.args[2] === :PairedUpperBoundary || return ex
    method = only(x for x in ex.args[end].args if Meta.isexpr(x,:function) && x.args[1] == :(install!()))
    body = method.args[end].args
    i = only(findall(==(:(Core.eval(K,publish))),body))
    body[i] = :(Core.eval(K,Main.BoundaryFullTiming.timed_publication(publish,:SUPPORT_NS)))
    i = only(findall(==(:(Core.eval(Main.DiagonalSuffixCache,updated))),body))
    body[i] = :(Core.eval(Main.DiagonalSuffixCache,Main.BoundaryFullTiming.timed_publication(updated,:SUFFIX_NS)))
    return ex
end

function install!()
    sibling = joinpath(@__DIR__,"../ft-paired-upper-traversal-screen/traversal.jl")
    Base.include(Main,sibling)
    Base.include(Main,joinpath(@__DIR__,"../ft-paired-upper-materialization-screen/materialize.jl"))
    screen = joinpath(@__DIR__,"../ft-paired-upper-rotation-boundary-screen")
    Base.include(map_boundary,Main,joinpath(screen,"boundary.jl"))
    Base.include(Main,joinpath(screen,"probe.jl"))
    Base.include(Main,joinpath(@__DIR__,"timing.jl"))
    Base.invokelatest() do
        Main.BoundaryFullTiming.install!()
    end
    return nothing
end

function worker(ex)
    if Meta.isexpr(ex,:function) && ex.args[1] == :(main())
        if LIMIT>0
            edit = Main.SparseElimination.replace_checked
            ex = edit(ex,:(options(typemax(Int))),:(options(Main.BoundaryFullWorker.LIMIT)),3)
            ex = edit(ex,:(r.status == JS.OPTIMAL && d["original_primal_feasible"]),
                :(r.status == JS.ITERATION_LIMIT && r.statistics.iterations == Main.BoundaryFullWorker.LIMIT))
            ex = edit(ex,:(cert[2] > 0 && cert[3] == 1 && ModeFailures[] == 0 &&
                           FactoryCounts[1] > 0 && !isnothing(LastType[])),
                :(ModeFailures[] == 0 && FactoryCounts[1] > 0 && !isnothing(LastType[])))
        end
        body = ex.args[end].args
        i = only(findall(==(:(fill!(FactoryCounts, 0))),body))
        insert!(body,i,:(Main.PairedUpperBoundary.ACTIVE[]=true))
        i = findlast(==(:(persist(OUTPUT, d))),body)
        insert!(body,i,:(d["paired_upper_fusion_live"]=Main.BoundaryFullTiming.report()))
    elseif Meta.isexpr(ex,:try) && occursin("invokelatest(main)",string(ex.args[1]))
        body = ex.args[1].args
        i = only(findall(==(:(Main.DiagonalSuffixIntegration.install!())),body))
        insert!(body,i+1,:(Main.BoundaryFullWorker.install!()))
    end
    return ex
end

function map_suffix(ex)
    Meta.isexpr(ex,:module) && ex.args[2] === :DiagonalSuffixIntegration || return ex
    method = only(x for x in ex.args[end].args if Meta.isexpr(x,:function) && x.args[1] == :(worker(ex)))
    body = method.args[end].args
    @assert last(body) == :(return ex)
    body[end] = :(return Main.BoundaryFullWorker.worker(ex))
    return ex
end

end

suffix = joinpath(pwd(),"diagnostics/ft-paired-upper-singleton-suffix-integrated/reproduce")
Base.include(BoundaryFullWorker.map_suffix,Main,joinpath(suffix,"suffix-loader.jl"))
Base.include(DiagonalSuffixIntegration.entry,Main,joinpath(DiagonalSuffixIntegration.PREVIOUS,"medium-worker.jl"))
