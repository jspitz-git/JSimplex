include("kernel.jl")
const INIT_SOURCE = joinpath(@__DIR__, "../ft-upper-init-search/init.jl")
Base.include(ex -> Meta.isexpr(ex, :module) ? ex : :(nothing), Main, INIT_SOURCE)

module LazyUpperSearch

const LIMIT = parse(Int, get(ENV, "FT_LAZY_LIMIT", string(typemax(Int))))
const STRIDE = parse(Int, get(ENV, "FT_LAZY_STRIDE", "247"))
const REPEATS = parse(Int, get(ENV, "FT_LAZY_REPEATS", "8"))
const ACTIVE = Ref(false)
const CALLS = Ref(0)
const UNAVAILABLE = Ref(0)
const ROWS = Dict{String,Any}[]
const HISTORY_SCRATCH = Ref{Any}(nothing)
const CAPTURE = Float64[]
const SPIKE = Float64[]

bits(a) = reinterpret(UInt64, a)

function candidate_definition(original)
    # Start with the prior, tested deferred preparation: every fallback
    # gets the original RHS. Replace only the sparse sign-template arm.
    ex = Main.NextUpper.definition(original, :deferred)
    ex.args[1].args[1] = :upper_lazy_zeros!
    hits = Ref(0)
    Main.UpperSigns.map_gap(ex, body -> begin
        init = :(Main.UpperSigns.initialize_zeros!(f.work, signs, c.uq, order.order[first]))
        edit = Main.SparseElimination.replace_checked
        body = edit(body, init, :(Main.LazyUpper.prepare_reached!(f.work, c.uq, order.order[first])))
        body = edit(body, :(f.work[ids[k]]), :(Main.LazyUpper.value_at(f.work, c.upper, signs, ids[k])))
        push!(body.args, :(lazy = true))
        body
    end, hits)
    @assert hits[] == 1
    pushfirst!(ex.args[2].args, :(local lazy = false))
    push!(ex.args[2].args, :(return lazy))
    return ex
end

function pending_history(f)
    # Use the original triangular row-update code on owned diagnostic
    # scratch. Reapplying pending operations doesn't touch the live cache.
    J = Main.JS
    before = f.row_cache
    cache = HISTORY_SCRATCH[]
    n = length(before.order)
    if isnothing(cache) || length(cache.order) != n
        cache = J.TriangularRowCache(Float64, n)
        HISTORY_SCRATCH[] = cache
    end
    copyto!(cache.order, before.order)
    cache.permuted = before.permuted
    empty!(cache.operations)
    for i in (before.update_count + 1):length(f.updates)
        J._append_compiled_rows!(cache, f.updates[i])
    end
    return cache.order
end

@inline function stage!(::Val{:reference}, f, rhs, columns, order, c, history)
    Main.JS._prepare_transpose_rhs!(f, rhs, order)
    Main.SparseRoute.upper!(f, rhs, columns, order)
    Main.CapturePermutation.copy_both!(CAPTURE, SPIKE, f.work, order.order, history)
    return false
end

@inline function stage!(::Val{:lazy}, f, rhs, columns, order, c, history)
    lazy = Main.SparseRoute.upper_lazy_zeros!(f, rhs, columns, order) === true
    if lazy
        Main.LazyUpper.copy_both!(CAPTURE, SPIKE, f.work, order.order, history, c.upper, c.signs)
    else
        Main.CapturePermutation.copy_both!(CAPTURE, SPIKE, f.work, order.order, history)
    end
    return lazy
end

function trial!(mode, f, rhs, columns, order, c, history, repeats)
    elapsed = UInt64(0)
    for _ in 1:repeats
        c.active = false
        start = time_ns()
        stage!(mode, f, rhs, columns, order, c, history)
        elapsed += time_ns() - start
    end
    return elapsed
end

function assert_outputs(c, expected_capture, expected_spike, expected_reached, expected_active)
    @assert bits(CAPTURE) == bits(expected_capture)
    @assert bits(SPIKE) == bits(expected_spike)
    @assert c.active == expected_active
    @assert length(c.uq) == length(expected_reached) && all(id -> c.upper[id], expected_reached)
    return nothing
end

@noinline function sample!(f, rhs, columns, order)
    S = Main.SparseRoute
    J = Main.JS
    P = Main.CapturePermutation
    if !P.available(f, rhs, order)
        UNAVAILABLE[] += 1
        return nothing
    end
    history = pending_history(f)
    resize!(CAPTURE, length(f.work))
    resize!(SPIKE, length(f.work))
    c = S.context(f)
    original_active, original_reached = c.active, copy(c.uq)
    reference, candidate = Val(:reference), Val(:lazy)
    try
        # Both repeated measurements start after real index refresh and
        # after warmup. Poison scratch only for the separate correctness test.
        trial!(reference, f, rhs, columns, order, c, history, 2)
        expected_capture, expected_spike = copy(CAPTURE), copy(SPIKE)
        expected_reached, expected_active = copy(c.uq), c.active
        expected_work = copy(f.work)

        fill!(f.work, NaN)
        c.active = false
        lazy = stage!(candidate, f, rhs, columns, order, c, history)
        assert_outputs(c, expected_capture, expected_spike, expected_reached, expected_active)
        lazy && Main.LazyUpper.materialize!(f.work, c.upper, c.signs)
        @assert bits(f.work) == bits(expected_work)
        trial!(candidate, f, rhs, columns, order, c, history, 2)

        times = Int[]
        allocated = Int[]
        for mode in (reference, candidate, candidate, reference)
            t = @timed trial!(mode, f, rhs, columns, order, c, history, REPEATS)
            assert_outputs(c, expected_capture, expected_spike, expected_reached, expected_active)
            push!(times, Int(t.value))
            push!(allocated, t.bytes)
        end
        push!(ROWS, Dict("call"=>CALLS[], "age"=>length(f.updates), "dimension"=>length(f.work),
                        "reach"=>length(expected_reached), "negative_zero"=>count(x -> iszero(x) && signbit(x), expected_work),
                        "lazy"=>lazy, "ns"=>times, "allocated_bytes"=>allocated))
    finally
        S.clear!(c.upper, c.uq)
        for id in original_reached
            S.mark!(c.upper, c.uq, id)
        end
        c.active = original_active
        J._prepare_transpose_rhs!(f, rhs, order)
    end
    return nothing
end

@inline function observe!(f, rhs, columns, order)
    ACTIVE[] && length(f.work) > 1024 || return nothing
    CALLS[] += 1
    CALLS[] % STRIDE == 0 || return nothing
    ACTIVE[] = false
    try
        sample!(f, rhs, columns, order)
    finally
        ACTIVE[] = true
    end
    return nothing
end

report() = Dict("calls"=>CALLS[], "stride"=>STRIDE, "repeats"=>REPEATS,
                "capture_unavailable"=>UNAVAILABLE[], "rows"=>ROWS)

function route_entry(ex)
    block = only(e for e in ex.args if Meta.isexpr(e, :module) && e.args[2] === :SparseRoute)
    body = block.args[end].args
    upper = only(e for e in body if Meta.isexpr(e, :function) && e.args[1] == :(upper!(f, rhs, columns, order)))
    push!(body, candidate_definition(upper))
    pushfirst!(upper.args[2].args, :(Main.LazyUpperSearch.observe!(f, rhs, columns, order)))
    return ex
end

function worker_entry(ex)
    Meta.isexpr(ex, :function) && ex.args[1] == :(main()) || return ex
    body = ex.args[2].args
    start = only(findall(==(:(fill!(FactoryCounts, 0))), body))
    insert!(body, start, :(Main.LazyUpperSearch.ACTIVE[] = true))
    finish = findlast(==(:(persist(OUTPUT, d))), body)
    insert!(body, finish, :(d["lazy_upper_zeros"] = Main.LazyUpperSearch.report()))
    if LIMIT < typemax(Int)
        edit = Main.SparseElimination.replace_checked
        ex = edit(ex, :(options(typemax(Int))), :(options(Main.LazyUpperSearch.LIMIT)), 3)
        ex = edit(ex, :(r.status == JS.OPTIMAL && d["original_primal_feasible"]),
            :(r.status == JS.ITERATION_LIMIT && r.statistics.iterations == Main.LazyUpperSearch.LIMIT))
        ex = edit(ex, :(cert[2] > 0 && cert[3] == 1 && ModeFailures[] == 0 &&
                     FactoryCounts[1] > 0 && !isnothing(LastType[])),
            :(ModeFailures[] == 0 && FactoryCounts[1] > 0 && !isnothing(LastType[])))
    end
    return ex
end

function map_support(ex)
    Meta.isexpr(ex, :module) && ex.args[2] === :SupportRefresh || return ex
    definitions = ex.args[end].args
    routing = only(e for e in definitions if Meta.isexpr(e, :function) && e.args[1] == :(add_context(ex)))
    @assert last(routing.args[2].args) == :(return ex)
    routing.args[2].args[end] = :(return Main.LazyUpperSearch.route_entry(ex))
    worker = only(e for e in definitions if Meta.isexpr(e, :function) && e.args[1] == :(worker_entry(ex)))
    @assert last(worker.args[2].args) == :(return ex)
    worker.args[2].args[end] = :(return Main.LazyUpperSearch.worker_entry(ex))
    return ex
end

function entry(ex)
    if ex == :(include("support-refresh.jl"))
        path = joinpath(@__DIR__, "../ft-upper-support-integrated/reproduce/support-refresh.jl")
        return :(Base.include(Main.LazyUpperSearch.map_support, Main, $path))
    end
    return ex
end

end

loader = ARGS[3] == "medium" ? "medium-worker.jl" : "ft-monitor-worker.jl"
Base.include(LazyUpperSearch.entry, Main,
             joinpath(@__DIR__, "../ft-upper-support-integrated/reproduce", loader))
