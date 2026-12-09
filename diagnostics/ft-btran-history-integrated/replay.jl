# Load the actual unprofiled worker methods without running its main solve.
using Serialization, SHA, TOML
const MODEL_WORKER, FIXTURES, DEST, REPLAY_REP, ROLE = ARGS
empty!(ARGS)
append!(ARGS, ["candidate","plain","runtime",DEST,REPLAY_REP])

function skip_main(ex)
    if ex isa Expr && ex.head === :try && occursin("invokelatest(main)", string(ex.args[1]))
        return :(nothing)
    end
    ex
end
Base.include(skip_main, Main, MODEL_WORKER)

const REPEATS = 256
checksum(path) = bytes2hex(open(sha256, path))
value_hash(v) = bytes2hex(sha256(reinterpret(UInt8, v)))

function snapshot(cache)
    (dirty=cache.upper_dirty, dirty_from=cache.upper_dirty_from,
     prefix_safe=cache.upper_prefix_safe, list=copy(cache.active_upper))
end

function restore_upper!(cache, saved)
    resize!(cache.active_upper, length(saved.list))
    copyto!(cache.active_upper, saved.list)
    cache.upper_dirty = saved.dirty
    cache.upper_dirty_from = saved.dirty_from
    cache.upper_prefix_safe = saved.prefix_safe
    nothing
end

function batch!(out, f, rhs, saved, ::Val{Restore}, repeats) where Restore
    total = UInt64(0)
    for _ in 1:repeats
        Restore && saved.dirty && restore_upper!(f.row_cache, saved)
        start = time_ns()
        JS.transpose_solve!(out, f, rhs)
        total += time_ns() - start
    end
    total
end

function replay()
    @assert Threads.nthreads() == BLAS.get_num_threads() == 1 && !isfile(DEST)
    @assert isdefined(Main, :GroupedHistory) == (ROLE == "candidate")
    @assert !isdefined(Main, :FTProfile) && !isdefined(Main, :FullOracle)
    states = TOML.parsefile(FIXTURES)["states"]
    @assert length(states) == 21
    rows = Dict{String,Any}[]
    for state in (REPLAY_REP == "1" ? states : reverse(states))
        @assert checksum(state["state_path"]) == state["state_sha256"]
        @assert checksum(state["output_path"]) == state["output_sha256"]
        data = deserialize(state["state_path"])
        f, values = data.factor, data.values
        row = iszero(data.row) ? values : JS._unit_transpose_rhs(f,values,data.row)
        out, expected = similar(values), deserialize(state["output_path"])
        saved = snapshot(f.row_cache)
        @assert saved.dirty == state["dirty"] && length(f.updates) == state["age"]
        @assert expected_factor(f)
        modes = (("warm",Val(false)),("recorded",Val(true)))
        for (mode, restore) in (REPLAY_REP == "1" ? modes : reverse(modes))
            batch!(out,f,row,saved,restore,8)
            t = @timed batch!(out,f,row,saved,restore,REPEATS)
            @assert reinterpret(UInt64,out) == reinterpret(UInt64,expected)
            @assert length(f.updates) == state["age"]
            terms = length(f.row_cache.operations)
            if ROLE == "candidate"
                @assert GroupedHistory.OWNER[].value === f.row_cache
                @assert GroupedHistory.INDEX.scanned == terms
            end
            push!(rows,Dict("id"=>state["id"],"kind"=>state["kind"],"mode"=>mode,
                 "terms"=>terms,
                 "rhs_sha256"=>value_hash(values),"out_sha256"=>value_hash(out),
                 "seconds"=>t.value/1e9,"wall_seconds"=>t.time,"compile_seconds"=>t.compile_time,
                 "gc_seconds"=>t.gctime,"allocations"=>Base.gc_alloc_count(t.gcstats),"bytes"=>t.bytes))
        end
    end
    persist(DEST,Dict("passed"=>true,"role"=>ROLE,"repeat"=>parse(Int,REPLAY_REP),
                      "manifest_sha256"=>checksum(FIXTURES),"repeats"=>REPEATS,"rows"=>rows))
    println("FINISHED ",ROLE," repeat=",REPLAY_REP," rows=",length(rows))
end
Base.invokelatest(replay)
