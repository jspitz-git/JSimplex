module RhsWorker
const ARM=ENV["FT_RHS_ARM"]
@assert ARM in ("bits","reference")
const LIMIT=parse(Int,ENV["FT_RHS_LIMIT"])

const CURRENT = joinpath(pwd(),"diagnostics/ft-paired-lower-integrated/reproduce")
function install!()
    Base.include(Main,joinpath(@__DIR__,"timing.jl"))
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
        kernel = Main.LowerIntegration.patch(kernel)
        body=kernel.args[end].args
        i=only(findall(==(:(gx=true)),body))
        j=only(findall(x->Meta.isexpr(x,Symbol("=")) && x.args[1]===:lower_ok,body))
        original=Expr(:block,body[i:j-1]...)
        # Insert timers around the same region in each process. Keep the
        # original outer guards, unpacking, audit and solve code verbatim.
        choice = :(Main.TimedRhs.eligible(mode,lower_data,a,b))
        selected = ARM == "bits" ? choice : false
        verify = LIMIT == 0 ? nothing : :(Main.TimedRhs.check!(lower_data,base,a,b,(gx,gy,nx,ny)))
        splice!(body,i:j-1,[:(begin
            t_rhs=time_ns()
            use_bits=$selected
            if use_bits
                gx,gy,nx,ny=Main.TimedRhs.prepare!(lower_data,base,a,b,Val(true))
            else
                $original
            end
            Main.TimedRhs.record!(time_ns()-t_rhs,use_bits,base.divide_scaling,n)
            $verify
        end)])
        Core.eval(Main.PackedPair,kernel)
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
    Meta.isexpr(ex,:module) && ex.args[2] === :LowerIntegration || return ex
    method = only(x for x in ex.args[end].args if Meta.isexpr(x,:function) && x.args[1] == :(worker(ex)))
    body = method.args[end].args
    @assert last(body) == :(return ex)
    body[end] = :(return Main.RhsWorker.worker(ex))
    return ex
end

end

Base.include(RhsWorker.loader,Main,joinpath(RhsWorker.CURRENT,"loader.jl"))
previous = SwapBoundaryIntegration.PREVIOUS
Base.include(LowerIntegration.entry,Main,joinpath(previous,"medium-worker.jl"))
