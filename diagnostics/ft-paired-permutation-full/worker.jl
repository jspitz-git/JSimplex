module RhsWorker
const LIMIT=parse(Int,ENV["FT_RHS_LIMIT"])

const CURRENT = joinpath(pwd(),"diagnostics/ft-paired-rhs-post-guard-integrated/reproduce")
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
        insert!(body,i,:(Main.TimedPerm.reset!()))
        i = findlast(==(:(persist(OUTPUT, d))),body)
        insert!(body,i,:(d["perm_time"]=Main.TimedPerm.report()))
    elseif Meta.isexpr(ex,:try) && occursin("invokelatest(main)",string(ex.args[1]))
        body = ex.args[1].args
        i = only(findall(==(:(Main.PairedFusionIntegration.install!())),body))
        insert!(body,i+1,:(Main.RhsWorker.install!()))
    end
    return ex
end

# Time the whole packed kernel and a single contiguous subinterval covering
# permutation, seed predicates, counts, inverse check and saving the spike.
function instrument!(kernel)
    body=kernel.args[end].args
    pushfirst!(body,:(paired_start=time_ns()))
    branch=only(x for x in body if Meta.isexpr(x,:if) && x.args[1]==:(isnothing(order)))
    upper=branch.args[end].args
    i=only(findall(==(:(gx=true)),upper))
    j=only(findall(==(:(JS._save_prepared_spike!(entry,FirstLane(upper_data),order))),upper))
    @assert i<j && count(x->Meta.isexpr(x,:for),upper[i:j-1])==1
    original=Expr(:block,upper[i:j-1]...)
    save=upper[j]
    splice!(upper,i:j,[quote
        perm_start=time_ns()
        fused_save=false
        if Main.TimedPerm.FUSED && Main.TimedPerm.eligible(mode,upper_data,lower_data,cache.order,order.order,n) &&
            Main.TimedPerm.can_fuse(entry,upper_data,lower_data,cache.order,order.order,order.positions)
            gx,gy,nx,ny,fused_save=Main.TimedPerm.permute!(5,upper_data,lower_data,cache.order,order.order,
                                        order.positions,entry.spike)
        else
            $original
        end
        if !fused_save
            $save
        end
        perm_elapsed=time_ns()-perm_start
        Main.TimedPerm.CHECK && Main.TimedPerm.check!(upper_data,lower_data,cache.order,order.order,entry,(gx,gy,nx,ny))
    end])
    @assert body[end]===:out
    insert!(body,length(body),quote
        if !isnothing(order)
            Main.TimedPerm.record!(perm_elapsed,time_ns()-paired_start,fused_save,n)
        end
    end)
    kernel
end

function loader(ex)
    Meta.isexpr(ex,:module) && ex.args[2] === :PostGuardIntegration || return ex
    method(sig)=only(x for x in ex.args[end].args if Meta.isexpr(x,:function) && x.args[1]==sig).args[end].args
    patch=method(:(patch(kernel)))
    @assert last(patch).head===:return
    patch[end]=quote
        original=Main.SparseElimination.replace_checked(kernel,
            :(Main.PairedRhsFixed.prepare!(lower_data,base,a,b)),
            :(Main.PairedRhsPostGuard.prepare!(lower_data,base,a,b)))
        return Main.RhsWorker.instrument!(original)
    end
    body=method(:(worker(ex)))
    @assert last(body)==:(return ex)
    body[end]=:(return Main.RhsWorker.worker(ex))
    return ex
end
end
Base.include(RhsWorker.loader,Main,joinpath(RhsWorker.CURRENT,"loader.jl"))
Base.include(PostGuardIntegration.entry,Main,joinpath(SwapBoundaryIntegration.PREVIOUS,"medium-worker.jl"))
