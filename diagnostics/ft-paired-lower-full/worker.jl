module LowerWorker

const CURRENT = joinpath(pwd(),"diagnostics/ft-paired-upper-lookahead-integrated/reproduce")
const LIMIT = parse(Int,ENV["FT_LOWER_LIMIT"])
const ARM = ENV["FT_LOWER_ARM"]
@assert ARM in ("index","reference")
function install!()
    Base.include(Main,joinpath(@__DIR__,"candidate.jl"))
    Base.invokelatest() do
        @assert Main.PairedFusionIntegration.INSTALLED[]
        @assert Main.LOWER_PROOF_VERSION == "arrays"
        # Obtain the actual final kernel from the last part of the installed
        # fusion transformation, leaving all earlier installations untouched.
        source = Main.PairedFusionIntegration.SOURCE
        install = Main.PairedUpperFusion.method(source,:install!)
        steps = install.args[end].args
        first = only(findall(==(:(kernel = Main.PairedSingletonIntegration.kernel_definition(pair_path))),steps))
        last = only(findall(==(:(Core.eval(P,kernel))),steps))
        path = joinpath(pwd(),"diagnostics/ft-ftran-history-integrated/reproduce/paired.jl")
        kernel = Core.eval(Main.PairedUpperFusion, :(let pair_path = $path
            $(steps[first:last-1]...)
            kernel
        end))
        edit = Main.SparseElimination.replace_checked
        kernel = edit(kernel,:(lower!(mode,lower_data,base.lower,sx,sy)),
            :(lower_stamp = Main.TimedLower.dispatch!(mode,lower_data,base.lower,sx,sy,lower_ok,f)))
        kernel = edit(kernel,:(columns=JS._dense_upper_columns(f)),quote
            Main.TimedLower.finish!(lower_stamp)
            columns=JS._dense_upper_columns(f)
        end)
        Core.eval(Main.PackedPair,kernel)
    end
    return nothing
end

function worker(ex)
    if Meta.isexpr(ex,:function) && ex.args[1] == :(main())
        if LIMIT > 0
            edit = Main.SparseElimination.replace_checked
            ex = edit(ex,:(options(typemax(Int))),:(options(Main.LowerWorker.LIMIT)),3)
            ex = edit(ex,:(r.status == JS.OPTIMAL && d["original_primal_feasible"]),
                :(r.status == JS.ITERATION_LIMIT && r.statistics.iterations == Main.LowerWorker.LIMIT))
            ex = edit(ex,:(cert[2] > 0 && cert[3] == 1 && ModeFailures[] == 0 &&
                           FactoryCounts[1] > 0 && !isnothing(LastType[])),
                :(ModeFailures[] == 0 && FactoryCounts[1] > 0 && !isnothing(LastType[])))
        end
        body = ex.args[end].args
        i = only(findall(==(:(fill!(FactoryCounts, 0))),body))
        insert!(body,i,:(Main.TimedLower.start!()))
        i = findlast(==(:(persist(OUTPUT, d))),body)
        insert!(body,i,:(d["paired_lower_full"]=Main.TimedLower.report()))
    elseif Meta.isexpr(ex,:try) && occursin("invokelatest(main)",string(ex.args[1]))
        body = ex.args[1].args
        i = only(findall(==(:(Main.PairedFusionIntegration.install!())),body))
        insert!(body,i+1,:(Main.LowerWorker.install!()))
    end
    return ex
end

function loader(ex)
    Meta.isexpr(ex,:module) && ex.args[2] === :LookaheadIntegration || return ex
    method = only(x for x in ex.args[end].args if Meta.isexpr(x,:function) && x.args[1] == :(worker(ex)))
    body = method.args[end].args
    @assert last(body) == :(return ex)
    body[end] = :(return Main.LowerWorker.worker(ex))
    return ex
end

end

Base.include(LowerWorker.loader,Main,joinpath(LowerWorker.CURRENT,"loader.jl"))
previous = SwapBoundaryIntegration.PREVIOUS
Base.include(LookaheadIntegration.entry,Main,joinpath(previous,"medium-worker.jl"))
