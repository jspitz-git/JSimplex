module UpperSweep

using TOML
const LIMIT = parse(Int, get(ENV, "FT_SWEEP_LIMIT", string(typemax(Int))))
const STRIDE = parse(Int, get(ENV, "FT_SWEEP_STRIDE", "173"))
const MAX_SAMPLES = parse(Int, get(ENV, "FT_SWEEP_SAMPLES", "48"))
const REPEATS = parse(Int, get(ENV, "FT_SWEEP_REPEATS", "8"))
const APPLY = get(ENV, "FT_SWEEP_APPLY", "")
const ACTIVE = Ref(false)
const CALLS = Ref(0)
const ROWS = Dict{String,Any}[]
const MODES = (:reference, :trusted, :prefix, :gaps)

@inline slot_at_or_after(columns, j, first) =
    searchsortedfirst(columns, j, first, length(columns), Base.Order.Forward)

function definition(original, mode)
    ex = deepcopy(original)
    ex.args[1].args[1] = Symbol(:upper_, mode, :!)
    mode === :reference && return ex

    edit = Main.SparseElimination.replace_checked
    body = ex.args[2].args
    guarded = only(x for x in body if Meta.isexpr(x, :block) && any(expr ->
        Meta.isexpr(expr, :if) && expr.args[1] == :(Main.UpperDiagonalShortcut.eligible(f, columns)), x.args))
    branch = only(x for x in guarded.args if Meta.isexpr(x, :if))
    fast = only(x for x in branch.args[2].args if Meta.isexpr(x, :for))
    fast_body = fast.args[2]
    arithmetic = Expr(:block)
    initialization = Expr(:block)
    for statement in fast_body.args
        if Meta.isexpr(statement, :if) && statement.args[1] == :(!c.upper[diagonal])
            break
        end
        push!(initialization.args, statement)
    end
    zero_test = only(x for x in fast_body.args if Meta.isexpr(x, :if) && x.args[1] == :(!c.upper[diagonal]))
    i = findfirst(==(zero_test), fast_body.args)
    append!(arithmetic.args, fast_body.args[(i+1):end])
    zero = deepcopy(zero_test.args[2])
    filter!(x -> !Meta.isexpr(x, :continue), zero.args)
    zero_loop = quote
        for slot in start:stop
            j = columns[slot]
            $initialization
            $zero
        end
    end
    split = :(length(columns) - searchsortedfirst(columns, first) + 1 <= 32)
    if mode !== :trusted
        guard = only(x for x in body if Meta.isexpr(x, :if) && x.args[1] == split)
        guard.args[1] = :(length(columns) - first_active + 1 <= 32)
        insert!(body, findfirst(==(guard), body), :(first_active = searchsortedfirst(columns, first)))
    end
    replacement = if mode === :trusted
        :(@inbounds $fast)
    elseif mode === :prefix
        edit(fast, :(j = columns), :(slot = first_active:length(columns))) |> suffix -> begin
            pushfirst!(suffix.args[2].args, :(j = columns[slot]))
            quote
                @inbounds begin
                    start = 1
                    stop = first_active - 1
                    $zero_loop
                    $suffix
                end
            end
        end
    else
        # The existing BFS queue holds unique physical ids. After the graph
        # is complete only clear! consumes it, so it can also order arithmetic.
        quote
            @inbounds if length(c.uq) <= 128 && 64 * length(c.uq) <= length(columns)
                positions = order.positions
                sort!(c.uq; by=id -> (@inbounds positions[id]), alg=Base.Sort.QuickSort)
                start = 1
                for id in c.uq
                    logical = positions[id]
                    slot = Main.UpperSweep.slot_at_or_after(columns, logical, start)
                    stop = slot - 1
                    $zero_loop
                    start = slot
                    if slot <= length(columns) && columns[slot] == logical
                        j = logical
                        $initialization
                        $arithmetic
                        start += 1
                    end
                end
                stop = length(columns)
                $zero_loop
            else
                $fast
            end
        end
    end
    branch.args[2] = edit(branch.args[2], fast, replacement)
    return ex
end

function variants!(ex)
    Meta.isexpr(ex, :module) && ex.args[2] === :SparseRoute || return ex
    body = ex.args[end].args
    i = only(findall(x -> Meta.isexpr(x, :function) && x.args[1] == :(upper!(f, rhs, columns, order)), body))
    original = body[i]
    append!(body, (definition(original, mode) for mode in MODES))
    if isempty(APPLY)
        body[i] = quote
            function upper!(f, rhs, columns, order)
                Main.UpperSweep.observe!(f, rhs, columns, order)
                upper_reference!(f, rhs, columns, order)
            end
        end
    else
        @assert Symbol(APPLY) in MODES
        body[i] = :(upper!(f, rhs, columns, order) = $(Symbol(:upper_, APPLY, :!))(f, rhs, columns, order))
    end
    return ex
end

function trial!(kernel::F, f, rhs, columns, order, repeats) where F
    elapsed = UInt64(0)
    state = Main.SparseRoute.context(f)
    for _ in 1:repeats
        state.active = false
        Main.JS._prepare_transpose_rhs!(f, rhs, order)
        start = time_ns()
        kernel(f, rhs, columns, order)
        elapsed += time_ns() - start
    end
    return elapsed
end

bits(x) = reinterpret(UInt64, x)

function verify_kernel!(kernel::F, f, rhs, columns, order, expected, state, reached, names) where F
    trial!(kernel, f, rhs, columns, order, 2)
    @assert bits(f.work) == bits(expected) names
    @assert state.active == !isnothing(reached) names
    if state.active
        @assert length(state.uq) == length(reached) && all(id -> state.upper[id], reached) names
    end
    return nothing
end

@noinline function sample!(f, rhs, columns, order)
    route = Main.SparseRoute
    reference = route.upper_reference!
    trial!(reference, f, rhs, columns, order, 2)
    state = route.context(f)
    expected = copy(f.work)
    reached = state.active ? copy(state.uq) : nothing
    kernels = (reference, route.upper_trusted!, route.upper_prefix!, route.upper_gaps!)
    first = f.positions[rhs.row]
    active_before = searchsortedfirst(columns, first) - 1
    visited = isnothing(reached) ? 0 : count(id -> insorted(order.positions[id], columns), reached)
    negative = isnothing(reached) ? 0 :
        count(j -> !state.upper[order.order[j]] && signbit(f.upper[j].values[end]), columns)
    for (mode, kernel) in zip(MODES, kernels)
        verify_kernel!(kernel, f, rhs, columns, order, expected, state, reached, (CALLS[], mode))
    end
    measurements = Dict{String,Any}[]
    for pair in ((1, 2), (1, 3), (1, 4), (4, 1), (3, 1), (2, 1))
        for index in pair
            t = @timed trial!(kernels[index], f, rhs, columns, order, REPEATS)
            @assert bits(f.work) == bits(expected)
            push!(measurements, Dict("mode"=>string(MODES[index]), "ns"=>Int(t.value),
                  "bytes"=>t.bytes, "allocations"=>Base.gc_alloc_count(t.gcstats),
                  "compile_seconds"=>t.compile_time))
        end
    end
    push!(ROWS, Dict("call"=>CALLS[], "dimension"=>length(f.work), "age"=>length(f.updates),
          "active_columns"=>length(columns), "before_seed"=>active_before, "reached"=>visited,
          "queue"=>isnothing(reached) ? 0 : length(reached), "negative_zeros"=>negative,
          "sparse"=>!isnothing(reached), "gap_branch"=>!isnothing(reached) &&
          length(reached) <= 128 && 64 * length(reached) <= length(columns),
          "repeats"=>REPEATS, "measurements"=>measurements))
    state.active = false
    Main.JS._prepare_transpose_rhs!(f, rhs, order)
    return nothing
end

@inline function observe!(f, rhs, columns, order)
    if ACTIVE[] && length(ROWS) < MAX_SAMPLES && length(f.work) > 1024
        CALLS[] += 1
        if CALLS[] % STRIDE == 0
            sample!(f, rhs, columns, order)
        end
    end
    return nothing
end

function output!(d)
    d["upper_sweep"] = Dict("applied"=>APPLY, "limit"=>LIMIT, "samples"=>length(ROWS))
    open(Main.OUTPUT * ".replay.toml", "w") do io
        TOML.print(io, Dict("rows"=>ROWS))
    end
    return nothing
end

function worker_entry(ex)
    Meta.isexpr(ex, :function) && ex.args[1] == :(main()) || return ex
    body = ex.args[2].args
    start = only(findall(==(:(fill!(FactoryCounts, 0))), body))
    insert!(body, start, :(Main.UpperSweep.ACTIVE[] = isempty(Main.UpperSweep.APPLY)))
    finish = findlast(==(:(persist(OUTPUT, d))), body)
    insert!(body, finish, :(Main.UpperSweep.output!(d)))
    if LIMIT < typemax(Int)
        edit = Main.SparseElimination.replace_checked
        ex = edit(ex, :(options(typemax(Int))), :(options(Main.UpperSweep.LIMIT)), 3)
        ex = edit(ex, :(r.status == JS.OPTIMAL && d["original_primal_feasible"]),
            :(r.status == JS.ITERATION_LIMIT && r.statistics.iterations == Main.UpperSweep.LIMIT))
        ex = edit(ex, :(cert[2] > 0 && cert[3] == 1 && ModeFailures[] == 0 &&
                     FactoryCounts[1] > 0 && !isnothing(LastType[])),
            :(ModeFailures[] == 0 && FactoryCounts[1] > 0 && !isnothing(LastType[])))
    end
    return ex
end

function upper_entry(ex)
    Meta.isexpr(ex, :module) && ex.args[2] === :UpperDiagonalShortcut || return ex
    body = ex.args[end].args
    route = only(x for x in body if Meta.isexpr(x, :function) && x.args[1] == :(route_entry(ex)))
    @assert last(route.args[2].args) == :(return ex)
    route.args[2].args[end] = :(return Main.UpperSweep.variants!(ex))
    worker = only(x for x in body if Meta.isexpr(x, :function) && x.args[1] == :(worker_entry(ex)))
    @assert last(worker.args[2].args) == :(return ex)
    worker.args[2].args[end] = :(return Main.UpperSweep.worker_entry(ex))
    return ex
end

function entry(ex)
    path = joinpath(@__DIR__, "../ft-upper-diagonal-integrated/reproduce/upper-diagonal.jl")
    ex == :(include("upper-diagonal.jl")) && return :(Base.include(Main.UpperSweep.upper_entry, Main, $path))
    return ex
end

end
