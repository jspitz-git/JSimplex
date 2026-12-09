module SpikeRetention

const PREVIOUS = joinpath(@__DIR__, "../../ft-ftran-history-integrated")

function begin_dse_spike!(factor, destination, direction)
    Main.JS._begin_prepared_spike!(factor, destination)
    return nothing
end

function begin_dse_spike!(factor, destination::Vector{Float64}, direction)
    cache = factor.row_cache.prepared
    if !isnothing(cache)
        next = cache.next
        other = 3 - next
        if cache.entries[next].destination === direction && isnothing(cache.entries[other].destination)
            # The paired DSE handoff does not need new spike data. Use the
            # unpublished slot and keep the original cursor advance.
            cache.next = other
            taken = nothing
            try
                taken = Main.JS._begin_prepared_spike!(factor, destination)
            finally
                cache.next = isnothing(taken) ? next : other
            end
            isnothing(taken) || Main.PairFT.note("protected_spikes")
            return nothing
        end
    end
    Main.JS._begin_prepared_spike!(factor, destination)
    return nothing
end

function light_entry(ex)
    ex isa Expr || return ex
    if Meta.isexpr(ex, :function) && ex.args[1] == :(direct_tau!(ws, s::State))
        body = ex.args[2].args
        old = :(JS._begin_prepared_spike!(f, out))
        i = only(findall(==(old), body))
        patched = deepcopy(ex)
        patched.args[2].args[i] =
            :(Main.SpikeRetention.begin_dse_spike!(f, out, ws.scratch.row_solution))
        restored = deepcopy(patched)
        restored.args[2].args[i] = old
        @assert isequal(restored, ex)
        return patched
    end
    return Expr(ex.head, map(light_entry, ex.args)...)
end

function load_entry(ex)
    if ex == :(include(joinpath(K, "light.jl")))
        return :(Base.include(Main.SpikeRetention.light_entry, Main, joinpath(K, "light.jl")))
    elseif ex isa Expr && ex.head in (:block, :toplevel)
        return Expr(ex.head, map(load_entry, ex.args)...)
    end
    return ex
end

function worker_entry(ex)
    if ex == :(load_kernel("light.jl"))
        return :(Base.include(Main.SpikeRetention.light_entry, Main, joinpath(KERNEL_DIR, "light.jl")))
    elseif ex == :(Base.include(Main.FTBtranMonitorWorker.light_entry, Main, joinpath(KERNEL_DIR, "light.jl")))
        return :(Base.include(x -> Main.SpikeRetention.light_entry(Main.FTBtranMonitorWorker.light_entry(x)),
                             Main, joinpath(KERNEL_DIR, "light.jl")))
    elseif Meta.isexpr(ex, :function) && ex.args[1] == :(main())
        body = ex.args[2].args
        i = findlast(==(:(persist(OUTPUT, d))), body)
        @assert !isnothing(i)
        insert!(body, i, :(d["spike_retention"] = true))
    elseif ex isa Expr && ex.head in (:block, :toplevel)
        return Expr(ex.head, map(worker_entry, ex.args)...)
    end
    return ex
end

function monitor_entry(ex)
    if Meta.isexpr(ex, :call) && ex.args[1] == :(Base.include) &&
            ex.args[2] in (:(FTBtranMonitorWorker.worker_entry), :(Main.BtranAlarmWorker.worker_entry))
        mapper = ex.args[2]
        ex.args[2] = :(x -> Main.SpikeRetention.worker_entry($mapper(x)))
    elseif ex isa Expr && ex.head in (:block, :toplevel)
        return Expr(ex.head, map(monitor_entry, ex.args)...)
    end
    return ex
end

function alarm_entry(ex)
    if Meta.isexpr(ex, :call) && ex.args[1:2] == [:(Base.include), :(BtranAlarmWorker.monitor_entry)]
        ex.args[2] = :(x -> Main.SpikeRetention.monitor_entry(BtranAlarmWorker.monitor_entry(x)))
    end
    return ex
end

end
