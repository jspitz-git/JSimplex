module FirstUpperScreen

include("reuse.jl")

const MODE = ENV["FT_PREP_SCREEN"]
const ACTIVE = Ref(false)
const ELIGIBLE = Ref(0)
const USED = Ref(0)
const ADOPTED = Ref(0)
const LIVE_NS = Ref(UInt64(0))
const SAMPLES = Dict{String,Any}[]
const REPEATS = 6

reset!(f) = Main.FreshUpper.reset_index!(f.row_cache)
reference!(f, signs) = Main.JS._sign_cached_index!(f, signs)
bulk!(f, signs) = (@assert try_bulk!(f, signs); f.row_cache.active_upper)

function time_refresh!(kernel::F, f, signs, buffers=nothing) where F
    elapsed = UInt64(0)
    for i in 1:REPEATS
        if buffers !== nothing
            f.row_cache.active_upper = buffers[i]
        end
        reset!(f)
        start = time_ns()
        kernel(f, signs)
        elapsed += time_ns() - start
    end
    return elapsed
end

function sample!(f, signs)
    cache = f.row_cache
    original_signs = copy(signs)
    owned_columns = cache.active_upper
    storage = owned_columns.ref.mem
    reference!(f, signs)
    @assert cache.upper_prefix_safe && !cache.upper_dirty
    expected_signs = copy(signs)
    expected_columns = copy(cache.active_upper)
    reset!(f)
    signs .= .!expected_signs
    bulk!(f, signs)
    @assert cache.active_upper == expected_columns && cache.active_upper.ref.mem === storage
    @assert signs == expected_signs && cache.upper_prefix_safe && !cache.upper_dirty
    @assert cache.upper_dirty_from == length(f.upper) + 1
    # Warm both the real kernels and the timing function on this factor.
    time_refresh!(reference!, f, signs)
    time_refresh!(bulk!, f, signs)
    time_refresh!(reference!, f, signs, [Int[] for _ in 1:REPEATS])
    forward = ("fresh", "reuse", "reuse", "fresh")
    bulk_order = ("reuse", "bulk", "bulk", "reuse")
    # Reverse which pair goes first across factors. Each factor runs both orders.
    orders = (forward, bulk_order)
    isodd(length(SAMPLES)) || (orders = map(o -> (o[2], o[1], o[4], o[3]), orders))
    batches = map(orders) do arms
        map(arms) do arm
            cache.active_upper = owned_columns
            buffers = arm == "fresh" ? [Int[] for _ in 1:REPEATS] : nothing
            kernel = arm == "bulk" ? bulk! : reference!
            timing = @timed time_refresh!(kernel, f, signs, buffers)
            @assert cache.active_upper == expected_columns && signs == expected_signs
            @assert cache.upper_prefix_safe && !cache.upper_dirty && cache.upper_dirty_from == length(f.upper) + 1
            Dict("arm"=>arm, "ns"=>Int(timing.value), "bytes"=>timing.bytes,
                 "allocations"=>Base.gc_alloc_count(timing.gcstats), "compile_seconds"=>timing.compile_time)
        end
    end
    push!(SAMPLES, Dict("columns"=>length(f.upper), "active_columns"=>length(expected_columns),
                        "repeats"=>REPEATS, "measurements"=>collect(Iterators.flatten(batches))))
    cache.active_upper = owned_columns
    reset!(f)
    copyto!(signs, original_signs)
    return nothing
end

function first_index!(f, signs)
    ACTIVE[] && MODE != "smoke" || return reference!(f, signs)
    ELIGIBLE[] += 1
    active = f.row_cache.active_upper
    ref = active.ref
    n = length(f.upper)
    reusable = length(ref.mem) >= n && Core.memoryrefoffset(ref) <= length(ref.mem) - n + 1
    if MODE == "replay" && reusable && n > 1024 && ELIGIBLE[] % 2 == 0
        sample!(f, signs)
    end
    start = time_ns()
    if MODE in ("replay", "bulk") && try_bulk!(f, signs)
        LIVE_NS[] += time_ns() - start
        USED[] += 1
        return active
    end
    result = reference!(f, signs)
    LIVE_NS[] += time_ns() - start
    return result
end

report() = Dict("mode"=>MODE, "first_refreshes"=>ELIGIBLE[], "bulk_uses"=>USED[],
                "live_ns"=>Int(LIVE_NS[]), "adopted"=>ADOPTED[], "samples"=>SAMPLES)

const LIMIT = parse(Int, ENV["FT_PREP_LIMIT"])
const ROOT = joinpath(pwd(), "diagnostics/ft-upper-fresh-refresh-integrated/reproduce")

function install!()
    MODE == "reference" && return nothing
    path = joinpath(Main.KERNEL_DIR, "reuse-slim.jl")
    mod = only(x for x in Meta.parseall(read(path, String)).args if Meta.isexpr(x, :module))
    refactor = only(x for x in mod.args[end].args if Meta.isexpr(x, :function) && x.args[1] == :(refactor!(f,B)))
    statements = refactor.args[2].args
    commit = only(findall(x -> Meta.isexpr(x, :for) && x.args[1] == :(name = fieldnames(typeof(f))), statements))
    insert!(statements, commit, :(if eltype(f.work) === Float64 && Main.FirstUpperScreen.try_adopt!(candidate, f)
        Main.FirstUpperScreen.ACTIVE[] && (Main.FirstUpperScreen.ADOPTED[] += 1)
    end))
    Core.eval(Main.ReuseSlim, refactor)
    return nothing
end

function map_worker(ex)
    if Meta.isexpr(ex, :function) && ex.args[1] == :(main())
        edit = Main.SparseElimination.replace_checked
        ex = edit(ex, :(options(typemax(Int))), :(options(Main.FirstUpperScreen.LIMIT)), 3)
        ex = edit(ex, :(r.status == JS.OPTIMAL && d["original_primal_feasible"]),
            :(r.status == JS.ITERATION_LIMIT && r.statistics.iterations == Main.FirstUpperScreen.LIMIT))
        ex = edit(ex, :(cert[2] > 0 && cert[3] == 1 && ModeFailures[] == 0 &&
                     FactoryCounts[1] > 0 && !isnothing(LastType[])),
            :(ModeFailures[] == 0 && FactoryCounts[1] > 0 && !isnothing(LastType[])))
        statements = ex.args[2].args
        start = only(findall(==(:(fill!(FactoryCounts, 0))), statements))
        insert!(statements, start, :(Main.FirstUpperScreen.ACTIVE[] = true))
        finish = findlast(==(:(persist(OUTPUT, d))), statements)
        insert!(statements, finish, :(d["first_upper_screen"] = Main.FirstUpperScreen.report()))
    elseif Meta.isexpr(ex, :try) && occursin("invokelatest(main)", string(ex.args[1]))
        start = ex.args[1].args
        i = only(findall(==(:(Main.FreshUpper.install!())), start))
        insert!(start, i + 1, :(Main.FirstUpperScreen.install!()))
    end
    return ex
end

function replace_once(ex, old, new)
    hits = Ref(0)
    function replace(x)
        if x == old
            hits[] += 1
            return new
        end
        return x isa Expr ? Expr(x.head, map(replace, x.args)...) : x
    end
    result = replace(ex)
    @assert hits[] == 1
    return result
end

function map_fresh(ex)
    Meta.isexpr(ex, :module) || return ex
    body = ex.args[end].args
    i = only(findall(x -> Meta.isexpr(x, :function) && x.args[1] == :(unsigned!(f, c)), body))
    body[i] = replace_once(body[i], :(columns = Main.JS._sign_cached_index!(f, c.signs)),
                           :(columns = Main.FirstUpperScreen.first_index!(f, c.signs)))
    worker = only(x for x in body if Meta.isexpr(x, :function) && x.args[1] == :(worker(ex)))
    @assert last(worker.args[2].args) == :(return ex)
    worker.args[2].args[end] = :(return Main.FirstUpperScreen.map_worker(ex))
    return ex
end

end

Base.include(FirstUpperScreen.map_fresh, Main, joinpath(FirstUpperScreen.ROOT, "fresh-refresh.jl"))
Base.include(FreshUpper.entry, Main,
             joinpath(FirstUpperScreen.ROOT, "../../ft-upper-lazy-zeros-integrated/reproduce/medium-worker.jl"))
