module UpperSigns

using TOML
const LIMIT = parse(Int, get(ENV, "FT_SIGN_LIMIT", string(typemax(Int))))
const STRIDE = parse(Int, get(ENV, "FT_SIGN_STRIDE", "247"))
const REPEATS = parse(Int, get(ENV, "FT_SIGN_REPEATS", "6"))
const SAMPLES = parse(Int, get(ENV, "FT_SIGN_SAMPLES", "48"))
const ACTIVE = Ref(false)
const U_CALLS = Ref(0)
const GAPS_CALLS = Ref(0)
const DIRTY_CALLS = Ref(0)
const SIGNABLE_DIRTY_CALLS = Ref(0)
const DIRTY_COLUMNS = Ref(0)
const U_ROWS = Dict{String,Any}[]
const INDEX_ROWS = Dict{String,Any}[]

function initialize_zeros!(work, signs, reached, seed)
    @inbounds @simd for i in eachindex(work, signs)
        work[i] = ifelse(signs[i], -0.0, 0.0)
    end
    # The reference visits each reachable column with a pristine zero or unit,
    # even if the diagonal in that column will later produce a negative zero.
    @inbounds for id in reached
        work[id] = 0.0
    end
    @inbounds work[seed] = 1.0
    return nothing
end

const GAP_CONDITION = :(length(c.uq) <= 128 && 64 * length(c.uq) <= length(columns))

function map_gap(ex, mapper, hits)
    if Meta.isexpr(ex, :if) && ex.args[1] == GAP_CONDITION
        hits[] += 1
        ex.args[2] = mapper(ex.args[2])
    elseif ex isa Expr
        for i in eachindex(ex.args)
            ex.args[i] = map_gap(ex.args[i], mapper, hits)
        end
    end
    return ex
end

function branchless(body)
    edit = Main.SparseElimination.replace_checked
    return edit(body, :(Main.UpperDiagonalShortcut.store_unreachable!(f.work, diagonal, d)),
                :(f.work[diagonal] = copysign(0.0, d)), 2)
end

function cached(body)
    loop = only(x for x in body.args if Meta.isexpr(x, :for) && x.args[1] == :(id = c.uq))
    hit = only(x for x in loop.args[2].args if Meta.isexpr(x, :if))
    return quote
        Main.UpperSigns.initialize_zeros!(f.work, signs, c.uq, order.order[first])
        positions = order.positions
        sort!(c.uq; by=id -> (@inbounds positions[id]), alg=Base.Sort.QuickSort)
        start = 1
        for id in c.uq
            logical = positions[id]
            slot = Main.UpperGaps.slot_at_or_after(columns, logical, start)
            start = slot
            $hit
        end
    end
end

function upper_definition(ex, name, mapper)
    result = deepcopy(ex)
    result.args[1].args[1] = name
    push!(result.args[1].args, :signs)
    hits = Ref(0)
    map_gap(result, mapper, hits)
    @assert hits[] == 1
    return result
end

function route_entry(ex)
    Meta.isexpr(ex, :module) && ex.args[2] === :SparseRoute || return ex
    body = ex.args[end].args
    i = only(findall(x -> Meta.isexpr(x, :function) && x.args[1] == :(upper!(f, rhs, columns, order)), body))
    original = body[i]
    append!(body, (upper_definition(original, :upper_sign_reference!, identity),
                   upper_definition(original, :upper_branchless!, branchless),
                   upper_definition(original, :upper_cached_signs!, cached)))
    hits = Ref(0)
    map_gap(original, e -> quote
        Main.UpperSigns.ACTIVE[] && length(f.work) > 1024 && (Main.UpperSigns.GAPS_CALLS[] += 1)
        $e
    end, hits)
    @assert hits[] == 1
    pushfirst!(original.args[2].args, :(Main.UpperSigns.observe_u!(f, rhs, columns, order)))
    return Expr(:toplevel, ex, :(Main.UpperSigns.install_index!(JS, ChainFT)))
end

function index_definition(original, J, chain)
    ex = deepcopy(original)
    ex.args[1] = chain.replace_types(ex.args[1])
    sig = chain.signature(ex)
    sig.args[1] = :_sign_reference_index!
    Core.eval(J, ex)

    candidate = deepcopy(ex)
    sig = chain.signature(candidate)
    sig.args[1] = :_sign_cached_index!
    push!(sig.args, :(signs::Vector{Bool}))
    dirty = only(x for x in candidate.args[2].args if Meta.isexpr(x, :if))
    loop = only(x for x in dirty.args[2].args if Meta.isexpr(x, :for))
    i = only(findall(e -> Meta.isexpr(e, :if), loop.args[2].args))
    loop.args[2].args[i] = quote
        if cache.upper_prefix_safe
            ids = column.indices.ids
            if identity
                @inbounds signs[ids[end]] = false
            elseif isempty(ids) || column.indices[end] != index
                cache.upper_prefix_safe = false
            else
                diagonal = column.values[end]
                if iszero(diagonal)
                    cache.upper_prefix_safe = false
                else
                    @inbounds signs[ids[end]] = signbit(diagonal)
                end
            end
        end
    end
    Core.eval(J, candidate)
    return nothing
end

function install_index!(J, chain)
    path = joinpath(dirname(pathof(J)), "triangular_rows.jl")
    ex = only(e for e in Meta.parseall(read(path, String)).args if Meta.isexpr(e, :function) &&
              chain.signature(e).args[1] === :_dense_upper_columns)
    index_definition(ex, J, chain)
    @eval J function _dense_upper_columns(f::Main.ChainFT.Factor{Float64})
        if Main.UpperSigns.ACTIVE[] && length(f.work) > 1024 && f.row_cache.upper_dirty
            Main.UpperSigns.observe_dirty!(f)
        end
        _sign_reference_index!(f)
    end
    return nothing
end

function context_trial!(kernel::F, f, rhs, columns, order, signs, repeats) where F
    elapsed = UInt64(0)
    state = Main.SparseRoute.context(f)
    for _ in 1:repeats
        state.active = false
        Main.JS._prepare_transpose_rhs!(f, rhs, order)
        start = time_ns()
        kernel(f, rhs, columns, order, signs)
        elapsed += time_ns() - start
    end
    return elapsed
end

bits(x) = reinterpret(UInt64, x)

reading(mode, t) = Dict("mode"=>mode, "ns"=>Int(t.value), "bytes"=>t.bytes,
                       "allocations"=>Base.gc_alloc_count(t.gcstats), "compile_seconds"=>t.compile_time)

@noinline function sample_u!(f, rhs, columns, order)
    route = Main.SparseRoute
    @assert !route.WORK && !Main.UpperDiagonalShortcut.AUDIT
    signs = fill(false, length(f.work))
    if Main.UpperDiagonalShortcut.eligible(f, columns)
        for j in columns
            signs[order.order[j]] = signbit(f.upper[j].values[end])
        end
    end
    state = route.context(f)
    kernels = (route.upper_sign_reference!, route.upper_branchless!, route.upper_cached_signs!)
    names = ("reference", "branchless", "signs")
    context_trial!(kernels[1], f, rhs, columns, order, signs, 2)
    expected = copy(f.work)
    selected = state.active ? copy(state.uq) : Int[]
    sparse = state.active
    gaps = sparse && length(selected) <= 128 && 64 * length(selected) <= length(columns)
    for k in kernels
        context_trial!(k, f, rhs, columns, order, signs, 2)
        @assert bits(f.work) == bits(expected) && state.active == sparse
        @assert !sparse || (length(state.uq) == length(selected) && all(id -> state.upper[id], selected))
    end
    data = Dict{String,Any}[]
    for pair in ((1, 2), (1, 3), (3, 1), (2, 1))
        for i in pair
            t = @timed context_trial!(kernels[i], f, rhs, columns, order, signs, REPEATS)
            @assert bits(f.work) == bits(expected)
            push!(data, reading(names[i], t))
        end
    end
    push!(U_ROWS, Dict("call"=>U_CALLS[], "dimension"=>length(f.work), "age"=>length(f.updates),
                       "columns"=>length(columns), "queue"=>length(selected), "sparse"=>sparse,
                       "gaps"=>gaps, "negative_diagonals"=>count(signs), "repeats"=>REPEATS,
                       "measurements"=>data))
    state.active = false
    Main.JS._prepare_transpose_rhs!(f, rhs, order)
    return nothing
end

@inline function observe_u!(f, rhs, columns, order)
    if ACTIVE[] && length(f.work) > 1024
        U_CALLS[] += 1
        if length(U_ROWS) < SAMPLES && U_CALLS[] % STRIDE == 0
            sample_u!(f, rhs, columns, order)
        end
    end
    return nothing
end

function restore!(cache, previous, first)
    resize!(cache.active_upper, length(previous))
    copyto!(cache.active_upper, previous)
    cache.upper_prefix_safe = true
    cache.upper_dirty = true
    cache.upper_dirty_from = first
    return nothing
end

function index_trial!(kernel::F, args::A, cache, previous, first, repeats) where {F,A}
    elapsed = UInt64(0)
    for _ in 1:repeats
        restore!(cache, previous, first)
        start = time_ns()
        kernel(args...)
        elapsed += time_ns() - start
    end
    return elapsed
end

@noinline function sample_index!(f, cache, first)
    reference = Main.JS._sign_reference_index!
    candidate = Main.JS._sign_cached_index!
    previous = copy(cache.active_upper)
    order = Main.JS._upper_order(f.upper)
    signs = fill(true, length(f.work))
    # Model a valid prefix and stale signs in the dirty suffix. A column
    # becoming an identity must clear any previous negative sign.
    for j in 1:first-1
        signs[order.order[j]] = signbit(f.upper[j].values[end])
    end
    index_trial!(reference, (f,), cache, previous, first, 2)
    expected = copy(cache.active_upper)
    safe = cache.upper_prefix_safe
    index_trial!(candidate, (f, signs), cache, previous, first, 2)
    @assert cache.active_upper == expected && cache.upper_prefix_safe == safe
    if safe
        for j in eachindex(f.upper)
            @assert signs[order.order[j]] == signbit(f.upper[j].values[end])
        end
    end
    data = Dict{String,Any}[]
    for name in ("reference", "signs", "signs", "reference")
        t = if name == "reference"
            @timed index_trial!(reference, (f,), cache, previous, first, REPEATS)
        else
            @timed index_trial!(candidate, (f, signs), cache, previous, first, REPEATS)
        end
        @assert cache.active_upper == expected && cache.upper_prefix_safe == safe &&
                !cache.upper_dirty && cache.upper_dirty_from == length(f.work) + 1
        push!(data, reading(name, t))
    end
    push!(INDEX_ROWS, Dict("call"=>DIRTY_CALLS[], "first"=>first, "dimension"=>length(f.work),
                           "dirty_columns"=>length(f.work)-first+1, "age"=>length(f.updates),
                           "safe"=>safe, "repeats"=>REPEATS, "measurements"=>data))
    restore!(cache, previous, first)
    return nothing
end

function observe_dirty!(f)
    cache = f.row_cache
    first = cache.upper_dirty_from
    DIRTY_CALLS[] += 1
    if cache.upper_prefix_safe
        SIGNABLE_DIRTY_CALLS[] += 1
        DIRTY_COLUMNS[] += length(f.work) - first + 1
        if length(INDEX_ROWS) < SAMPLES && SIGNABLE_DIRTY_CALLS[] % STRIDE == 0
            sample_index!(f, cache, first)
        end
    end
    return nothing
end

function output!()
    open(Main.OUTPUT * ".signs.toml", "w") do io
        TOML.print(io, Dict("u"=>U_ROWS, "index"=>INDEX_ROWS, "u_calls"=>U_CALLS[], "gap_calls"=>GAPS_CALLS[],
                            "dirty_calls"=>DIRTY_CALLS[], "signable_dirty_calls"=>SIGNABLE_DIRTY_CALLS[],
                            "dirty_columns"=>DIRTY_COLUMNS[]))
    end
    return nothing
end

function worker_entry(ex)
    if Meta.isexpr(ex, :function) && ex.args[1] == :(main())
        body = ex.args[2].args
        start = only(findall(==(:(fill!(FactoryCounts, 0))), body))
        insert!(body, start, :(Main.UpperSigns.ACTIVE[] = true))
        finish = findlast(==(:(persist(OUTPUT, d))), body)
        insert!(body, finish, :(Main.UpperSigns.output!()))
        if LIMIT < typemax(Int)
            edit = Main.SparseElimination.replace_checked
            ex = edit(ex, :(options(typemax(Int))), :(options(Main.UpperSigns.LIMIT)), 3)
            ex = edit(ex, :(r.status == JS.OPTIMAL && d["original_primal_feasible"]),
                :(r.status == JS.ITERATION_LIMIT && r.statistics.iterations == Main.UpperSigns.LIMIT))
            ex = edit(ex, :(cert[2] > 0 && cert[3] == 1 && ModeFailures[] == 0 &&
                         FactoryCounts[1] > 0 && !isnothing(LastType[])),
                :(ModeFailures[] == 0 && FactoryCounts[1] > 0 && !isnothing(LastType[])))
        end
    end
    return ex
end

function diagonal_entry(ex)
    Meta.isexpr(ex, :module) && ex.args[2] === :UpperDiagonalShortcut || return ex
    worker = only(x for x in ex.args[end].args if Meta.isexpr(x, :function) && x.args[1] == :(worker_entry(ex)))
    @assert last(worker.args[2].args) == :(return ex)
    worker.args[2].args[end] = :(return Main.UpperSigns.worker_entry(ex))
    return ex
end

function sparse_entry(ex)
    ex = Main.UpperGaps.predecessor_entry(ex)
    if Meta.isexpr(ex, :call) && ex.args[1:2] == [:(Base.include), :(Main.UpperGaps.diagonal_entry)]
        ex.args[2] = :(x -> Main.UpperSigns.diagonal_entry(Main.UpperGaps.diagonal_entry(x)))
    end
    return ex
end

function gaps_entry(ex)
    Meta.isexpr(ex, :module) && ex.args[2] === :UpperGaps || return ex
    route = only(x for x in ex.args[end].args if Meta.isexpr(x, :function) && x.args[1] == :(route_entry(ex)))
    @assert last(route.args[2].args) == :(return ex)
    route.args[2].args[end] = :(return Main.UpperSigns.route_entry(ex))
    return ex
end

function entry(ex)
    if ex == :(include("upper-gaps.jl"))
        path = joinpath(@__DIR__, "../ft-upper-gaps-integrated/reproduce/upper-gaps.jl")
        return :(Base.include(Main.UpperSigns.gaps_entry, Main, $path))
    elseif Meta.isexpr(ex, :call) && length(ex.args) == 4 &&
            ex.args[1:2] == [:(Base.include), :(UpperGaps.predecessor_entry)]
        ex.args[2] = :(Main.UpperSigns.sparse_entry)
    end
    return ex
end

end
