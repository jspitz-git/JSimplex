module DiagonalSuffixWorker
const ARM=ENV["FT_PAIRED_UPPER_ARM"]
@assert ARM in ("reference", "suffix")
const LIMIT=parse(Int,ENV["FT_PAIRED_UPPER_LIMIT"])

function install!()
    Base.include(Main,joinpath(@__DIR__,"../ft-paired-upper-singleton-rebuild-census/probe.jl"))
    Base.include(Main,joinpath(@__DIR__,"probe.jl"))
    Base.invokelatest(Main.DiagonalSuffixProbe.install!, ARM == "suffix")
    return nothing
end

function worker(ex)
    if Meta.isexpr(ex,:function) && ex.args[1]==:(main())
        if LIMIT>0
            edit=Main.SparseElimination.replace_checked
            ex=edit(ex,:(options(typemax(Int))),:(options(Main.DiagonalSuffixWorker.LIMIT)),3)
            ex=edit(ex,:(r.status == JS.OPTIMAL && d["original_primal_feasible"]),
                :(r.status == JS.ITERATION_LIMIT && r.statistics.iterations == Main.DiagonalSuffixWorker.LIMIT))
            ex=edit(ex,:(cert[2] > 0 && cert[3] == 1 && ModeFailures[] == 0 &&
                         FactoryCounts[1] > 0 && !isnothing(LastType[])),
                :(ModeFailures[] == 0 && FactoryCounts[1] > 0 && !isnothing(LastType[])))
        end
        body=ex.args[end].args
        i=only(findall(==(:(fill!(FactoryCounts, 0))),body))
        insert!(body,i,:(Main.DiagonalSuffixProbe.ACTIVE[]=true))
        i=findlast(==(:(persist(OUTPUT, d))),body)
        insert!(body,i,:(d["diagonal_maintenance"]=Main.DiagonalSuffixProbe.report()))
    elseif Meta.isexpr(ex,:try) && occursin("invokelatest(main)",string(ex.args[1]))
        body=ex.args[1].args
        i=only(findall(==(:(Main.PairedSingletonIntegration.install!())),body))
        insert!(body,i+1,:(Main.DiagonalSuffixWorker.install!()))
    end
    return ex
end

function map_cache(ex)
    Meta.isexpr(ex,:module) && ex.args[2]===:PairedSingletonIntegration || return ex
    method=only(x for x in ex.args[end].args if Meta.isexpr(x,:function) && x.args[1]==:(worker(ex)))
    body=method.args[end].args
    @assert last(body)==:(return ex)
    body[end]=:(return Main.DiagonalSuffixWorker.worker(ex))
    return ex
end
end

suite=joinpath(pwd(),"diagnostics/ft-paired-upper-singleton-cache-integrated/reproduce")
Base.include(DiagonalSuffixWorker.map_cache,Main,joinpath(suite,"singleton-cache.jl"))
Base.include(PairedSingletonIntegration.entry,Main,joinpath(PairedSingletonIntegration.PREVIOUS,"medium-worker.jl"))
