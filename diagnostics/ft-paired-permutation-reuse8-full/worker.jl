include("pivots.jl")
module RhsWorker
const LIMIT=parse(Int,ENV["FT_RHS_LIMIT"])

const CURRENT = joinpath(pwd(),"diagnostics/ft-paired-permutation-fixed-integrated/reproduce")
function install!()
    Base.include(Main,joinpath(@__DIR__,"timing.jl"))
    Base.invokelatest() do
        @assert Main.PairedFusionIntegration.INSTALLED[]
        @assert Main.LOWER_PROOF_VERSION == "arrays"
        Main.PhaseFT.install!()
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
        insert!(body,i,:(begin Main.TimedPerm.reset!();Main.PhaseFT.reset!() end))
        i = findlast(==(:(persist(OUTPUT, d))),body)
        insert!(body,i,:(begin d["perm_time"]=Main.TimedPerm.report();d["pivots"]=Main.PhaseFT.report() end))
    elseif Meta.isexpr(ex,:try) && occursin("invokelatest(main)",string(ex.args[1]))
        body = ex.args[1].args
        i = only(findall(==(:(Main.PairedFusionIntegration.install!())),body))
        insert!(body,i+1,:(Main.RhsWorker.install!()))
    end
    return ex
end

# The candidate replaces only the eligible fused call. Both arms include
# the identical alias checks, inverse verification and original fallback.
function instrument!(kernel)
    if ENV["FT_PERM_ARM"]=="reuse8"
        kernel=Main.SparseElimination.replace_checked(kernel,
            :((gx,gy,nx,ny,fused_save)=Main.PairedPermutationFixed.permute!(upper_data,lower_data,cache.order,order.order,order.positions,entry.spike)),
            quote
                perm_flags,used_scratch=Main.TimedPerm.permute!(5,upper_data,lower_data,cache.order,order.order,order.positions,entry.spike)
                gx,gy,nx,ny,fused_save=perm_flags
                if used_scratch
                    upper_data=lower_data
                end
            end)
    end
    body=kernel.args[end].args
    pushfirst!(body,:(paired_start=time_ns()))
    branch=only(x for x in body if Meta.isexpr(x,:if) && x.args[1]==:(isnothing(order)))
    upper=branch.args[end].args
    fragment=only(x for x in upper if Meta.isexpr(x,:block) && (:(fused_save=false) in x.args))
    @assert count(x->Meta.isexpr(x,:if) && x.args[1]==:(!fused_save),fragment.args)==1
    pushfirst!(fragment.args,:(perm_start=time_ns()))
    pushfirst!(fragment.args,:(used_scratch=false))
    push!(fragment.args,:(perm_elapsed=time_ns()-perm_start))
    if LIMIT>0
        # The candidate can overwrite L. Preserve its input for the prefix oracle only.
        pushfirst!(fragment.args,:(original_lower=copy(lower_data)))
        push!(fragment.args,:(Main.TimedPerm.check!(upper_data,original_lower,cache.order,order.order,entry,(gx,gy,nx,ny))))
    end
    @assert body[end]===:out
    insert!(body,length(body),quote
        if !isnothing(order)
            Main.TimedPerm.record!(perm_elapsed,time_ns()-paired_start,fused_save,used_scratch,n)
        end
    end)
    kernel
end

function loader(ex)
    Meta.isexpr(ex,:module) && ex.args[2] === :FixedPermutationIntegration || return ex
    method(sig)=only(x for x in ex.args[end].args if Meta.isexpr(x,:function) && x.args[1]==sig).args[end].args
    patch=method(:(patch(kernel)))
    @assert last(patch)===:kernel
    patch[end]=:(return Main.RhsWorker.instrument!(kernel))
    body=method(:(worker(ex)))
    @assert last(body)==:(return ex)
    body[end]=:(return Main.RhsWorker.worker(ex))
    return ex
end
end
Base.include(RhsWorker.loader,Main,joinpath(RhsWorker.CURRENT,"loader.jl"))
Base.include(FixedPermutationIntegration.entry,Main,joinpath(SwapBoundaryIntegration.PREVIOUS,"medium-worker.jl"))
