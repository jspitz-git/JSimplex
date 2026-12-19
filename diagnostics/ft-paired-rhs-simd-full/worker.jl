module RhsWorker
const LIMIT=parse(Int,ENV["FT_RHS_LIMIT"])

const CURRENT = joinpath(pwd(),"diagnostics/ft-paired-rhs-integrated/reproduce")
function install!()
    Base.include(Main,joinpath(@__DIR__,"timing.jl"))
    Base.invokelatest() do
        @assert Main.PairedFusionIntegration.INSTALLED[]
        @assert Main.LOWER_PROOF_VERSION == "arrays"
    end
    return nothing
end

function worker(ex)
    if Meta.isexpr(ex,:function) && ex.args[1] == :(main())
        if LIMIT > 0
            edit=Main.SparseElimination.replace_checked
            ex=edit(ex,:(options(typemax(Int))),:(options(Main.RhsWorker.LIMIT)),3)
            ex=edit(ex,:(r.status == JS.OPTIMAL && d["original_primal_feasible"]),
                :(r.status == JS.ITERATION_LIMIT && r.statistics.iterations == Main.RhsWorker.LIMIT))
            ex=edit(ex,:(cert[2] > 0 && cert[3] == 1 && ModeFailures[] == 0 &&
                           FactoryCounts[1] > 0 && !isnothing(LastType[])),
                :(ModeFailures[] == 0 && FactoryCounts[1] > 0 && !isnothing(LastType[])))
        end
        body = ex.args[end].args
        i = only(findall(==(:(fill!(FactoryCounts, 0))),body))
        insert!(body,i,:(Main.TimedRhs.reset!()))
        i = findlast(==(:(persist(OUTPUT, d))),body)
        insert!(body,i,:(d["rhs_time"]=Main.TimedRhs.report()))
    elseif Meta.isexpr(ex,:try) && occursin("invokelatest(main)",string(ex.args[1]))
        body = ex.args[1].args
        i = only(findall(==(:(Main.PairedFusionIntegration.install!())),body))
        insert!(body,i+1,:(Main.RhsWorker.install!()))
    end
    return ex
end

function loader(ex)
    Meta.isexpr(ex,:module) && ex.args[2] === :RhsIntegration || return ex
    edit = only(x for x in ex.args[end].args if Meta.isexpr(x,:function) && x.args[1] == :(patch(kernel)))
    site = only(x for x in edit.args[end].args if Meta.isexpr(x,:(=)) && x.args[1] === :fast)
    expected=:(Main.PairedRhs.prepare!(lower_data,base,a,b))
    call=only(x for x in site.args[2].args[1].args if Meta.isexpr(x,:(=)))
    @assert call.args[2] == expected
    call.args[2] = :(Main.TimedRhs.prepare!(lower_data,base,a,b))
    method = only(x for x in ex.args[end].args if Meta.isexpr(x,:function) && x.args[1] == :(worker(ex)))
    body = method.args[end].args
    @assert last(body) == :(return ex)
    body[end] = :(return Main.RhsWorker.worker(ex))
    return ex
end

end

Base.include(RhsWorker.loader,Main,joinpath(RhsWorker.CURRENT,"loader.jl"))
previous = SwapBoundaryIntegration.PREVIOUS
Base.include(RhsIntegration.entry,Main,joinpath(previous,"medium-worker.jl"))
