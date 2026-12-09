module MediumSpikeReference

const EVERY = 64
const TRACE_PATH = ARGS[4] * ".trajectory.tsv"
const SAMPLES = Ref(0)
const SAMPLE_NS = Ref(UInt64(0))

@inline function observe!(w, reason)
    reason === :pivot_completed && Main.FTBtranMonitor.ACTIVE[] || return nothing
    f = w.factorization
    f isa Main.ChainFT.Factor || return nothing
    age = length(f.updates)
    (age == 1 || (age > 0 && age % EVERY == 0)) || return nothing
    sample!(w, f, age)
    return nothing
end

@noinline function sample!(w, f, age)
    started = time_ns()
    pivot = w.progress.iteration_offset + w.iterations
    cycle = w.progress.refactorization_offset + w.refactorizations
    stored = sum(c -> length(c.values), f.upper; init=0)
    violation, count = Main.JS.primal_infeasibility_summary(w)
    println(Main.TRAJECTORY, pivot, '\t', cycle, '\t', age, '\t', stored, '\t', count, '\t', violation)
    flush(Main.TRAJECTORY)
    SAMPLES[] += 1
    SAMPLE_NS[] += time_ns() - started
    return nothing
end

report() = Dict("path" => TRACE_PATH, "stride" => EVERY, "records" => SAMPLES[],
                "sample_seconds" => SAMPLE_NS[] / 1e9)

function install!(J)
    @eval J function _simplex_event!(workspace::SimplexWorkspace, reason::Symbol)
        Main.MediumSpikeReference.observe!(workspace, reason)
        _diagnostic_event!(workspace.progress.diagnostics, reason, workspace)
    end
    return nothing
end

function worker(ex)
    if Meta.isexpr(ex, :function) && ex.args[1] == :(main())
        Main.FullSolveInput.map_worker(ex)
        body = ex.args[2].args
        i = findlast(==(:(persist(OUTPUT, d))), body)
        @assert !isnothing(i)
        insert!(body, i, :(d["fill_feasibility_trace"] = Main.MediumSpikeReference.report()))
    elseif ex isa Expr && ex.head in (:block, :toplevel)
        return Expr(ex.head, map(worker, ex.args)...)
    elseif Meta.isexpr(ex, :try) && occursin("invokelatest(main)", string(ex.args[1]))
        return Expr(:block, :(Main.MediumSpikeReference.install!(JS)), ex)
    end
    return ex
end

# Compose after the integrated spike and BTRAN-alarm worker mappings.
function monitor_worker(ex)
    ex = Main.SpikeRetention.monitor_entry(Main.BtranAlarmWorker.monitor_entry(ex))
    if Meta.isexpr(ex, :block)
        # The alarm mapper wraps the worker include with an unmapped setup include.
        includes_worker(x) = Meta.isexpr(x, :call) && length(x.args) == 4 &&
                             x.args[1] == :(Base.include) && x.args[3] === :Main
        nested = only(filter(includes_worker, ex.args))
        mapper = nested.args[2]
        nested.args[2] = :(x -> Main.MediumSpikeReference.worker($mapper(x)))
    end
    return ex
end

function alarm_loader(ex)
    ex = Main.SpikeRetention.alarm_entry(ex)
    if Meta.isexpr(ex, :call) && ex.args[1] == :(Base.include)
        ex.args[2] = :(Main.MediumSpikeReference.monitor_worker)
    end
    return ex
end

function entry(ex)
    # Keep the canonical active-mode branch and change its include mapper.
    if Meta.isexpr(ex, :call) && ex.args[1:2] == [:(Base.include), :(SpikeRetention.alarm_entry)]
        ex.args[2] = :(Main.MediumSpikeReference.alarm_loader)
    elseif ex isa Expr && ex.head in (:if, :elseif, :block, :toplevel)
        return Expr(ex.head, map(entry, ex.args)...)
    end
    return ex
end

end

@assert ENV["FT_BTRAN_MONITOR_MODE"] == "refactor"
Base.include(ex -> Meta.isexpr(ex, :module) ? ex : :(nothing), Main,
             joinpath(@__DIR__, "../ft-first-cluster-full-solve/reference.jl"))
isfile(MediumSpikeReference.TRACE_PATH) && error("Trajectory already exists")
const TRAJECTORY = open(MediumSpikeReference.TRACE_PATH, "w")
try
    println(TRAJECTORY, "pivot\tcycle\tage\tupper_entries\tprimal_count\tprimal_violation_sum")
    flush(TRAJECTORY)
    Base.include(MediumSpikeReference.entry, Main, ENV["FT_MONITOR_ENTRYPOINT"])
finally
    close(TRAJECTORY)
end
