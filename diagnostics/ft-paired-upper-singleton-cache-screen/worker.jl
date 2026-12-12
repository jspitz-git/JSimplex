module SingletonProbeLoader
const LIMIT=parse(Int,ENV["FT_SINGLETON_PROBE_LIMIT"])

function worker(ex)
    if Meta.isexpr(ex,:function) && ex.args[1]==:(main())
        edit=Main.SparseElimination.replace_checked
        ex=edit(ex,:(options(typemax(Int))),:(options(Main.SingletonProbeLoader.LIMIT)),3)
        ex=edit(ex,:(r.status == JS.OPTIMAL && d["original_primal_feasible"]),
            :(r.status == JS.ITERATION_LIMIT && r.statistics.iterations == Main.SingletonProbeLoader.LIMIT))
        ex=edit(ex,:(cert[2] > 0 && cert[3] == 1 && ModeFailures[] == 0 &&
                     FactoryCounts[1] > 0 && !isnothing(LastType[])),
            :(ModeFailures[] == 0 && FactoryCounts[1] > 0 && !isnothing(LastType[])))
        body=ex.args[end].args
        i=only(findall(==(:(fill!(FactoryCounts, 0))),body))
        insert!(body,i,:(Main.SingletonUpperProbe.ACTIVE[]=true))
        i=findlast(==(:(persist(OUTPUT, d))),body)
        insert!(body,i,:(d["singleton_upper_probe"]=Main.SingletonUpperProbe.report()))
    elseif Meta.isexpr(ex,:try) && occursin("invokelatest(main)",string(ex.args[1]))
        body=ex.args[1].args
        i=only(findall(==(:(Main.PairedUpperDiagonal.install!())),body))
        insert!(body,i+1,:(Main.SingletonProbeLoader.install!()))
    end
    return ex
end

function install!()
    Base.include(Main,joinpath(@__DIR__,"cache-probe.jl"))
    Base.invokelatest(() -> Main.SingletonUpperProbe.install!())
    return nothing
end

function map_integrated(ex)
    Meta.isexpr(ex,:module) && ex.args[2]===:PairedUpperDiagonal || return ex
    method=only(x for x in ex.args[end].args if Meta.isexpr(x,:function) && x.args[1]==:(worker(ex)))
    body=method.args[end].args
    @assert last(body)==:(return ex)
    body[end]=:(return Main.SingletonProbeLoader.worker(ex))
    return ex
end
end

suite=joinpath(pwd(),"diagnostics/ft-paired-upper-diagonal-integrated/reproduce")
Base.include(SingletonProbeLoader.map_integrated,Main,joinpath(suite,"paired-upper-diagonal.jl"))
Base.include(PairedUpperDiagonal.entry,Main,joinpath(PairedUpperDiagonal.PREVIOUS,"medium-worker.jl"))
