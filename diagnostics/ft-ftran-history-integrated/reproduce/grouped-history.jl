module GroupedHistory

mutable struct GroupIndex
    groups::Vector{Tuple{Int,Int}}  # (first slot in forward order, read row)
    scanned::Int
    last_self_write::Bool
end
GroupIndex() = GroupIndex(Tuple{Int,Int}[], 0, false)

function clear!(index)
    empty!(index.groups)
    index.scanned = 0
    index.last_self_write = false
    nothing
end

function extend!(index, ops)
    length(ops) < index.scanned && clear!(index)
    previous = isempty(index.groups) ? 0 : last(index.groups)[2]
    for k in index.scanned+1:length(ops)
        reader, writer, _ = ops[k]
        self_write = reader == writer
        if reader != previous || self_write || index.last_self_write
            push!(index.groups, (k, reader))
        end
        index.last_self_write = self_write
        previous = reader
    end
    index.scanned = length(ops)
    index.groups
end

function replay!(work, ops, groups, ::Val{Guard}) where Guard
    last_slot = length(ops)
    for (first_slot, reader) in Iterators.reverse(groups)
        value = work[reader]
        for k in last_slot:-1:first_slot
            _, writer, coefficient = ops[k]
            work[writer] += coefficient * value
            if Guard && !isfinite(work[writer])
                return length(ops) - k + 1
            end
        end
        last_slot = first_slot - 1
    end
    0
end

const AUDIT = get(ENV, "FT_SUPPORT_WORK", "0") == "1"
const INDEX = GroupIndex()
const OWNER = Ref(WeakRef(nothing))
const BYPASS = Ref(false)
const STATS = zeros(Int, 7)

function invalidate!(cache)
    if OWNER[].value === cache
        OWNER[] = WeakRef(nothing)
        clear!(INDEX)
    end
    nothing
end

function reset!()
    fill!(STATS, 0)
    cache = OWNER[].value
    isnothing(cache) || invalidate!(cache)
    clear!(INDEX)
    @assert !BYPASS[]
    nothing
end

@inline use(work) = work isa Vector{Float64} && !BYPASS[] && Main.SparseRoute.ENABLED[]

function prepare!(cache)
    if OWNER[].value !== cache
        OWNER[] = WeakRef(cache)
        clear!(INDEX)
        AUDIT && (STATS[4] += 1)
    end
    old = INDEX.scanned
    ops = cache.operations
    groups = extend!(INDEX, ops)
    if AUDIT
        before = length(ops) < old ? 0 : old
        STATS[1] += 1
        STATS[2] += length(ops)
        STATS[3] += length(groups)
        STATS[5] += length(ops) - before
        STATS[6] = max(STATS[6], sizeof(groups.ref.mem))
    end
    groups
end

function original_finish!(destination, f, order)
    AUDIT && (STATS[7] += 1)
    former = BYPASS[]
    BYPASS[] = true
    try
        return Main.SparseRoute.original_finish!(destination, f, order)
    finally
        BYPASS[] = former
    end
end

report() = Dict("enabled"=>true, "calls"=>STATS[1], "original_reads"=>STATS[2],
                "group_reads"=>STATS[3], "owner_switches"=>STATS[4],
                "index_terms_scanned"=>STATS[5], "peak_group_capacity_bytes"=>STATS[6],
                "fallbacks"=>STATS[7])

function install_reset!(js, original)
    sig = Main.ChainFT.replace_types(original.args[1])
    body = Expr(:block, :(Main.GroupedHistory.invalidate!(factor.row_cache)), original.args[2])
    @assert isequal(body.args[2], original.args[2])
    Core.eval(js, Expr(:function, sig, body))
    nothing
end

function strip_lines(x)
    x isa Expr || return x
    Expr(x.head, (strip_lines(y) for y in x.args if !(y isa LineNumberNode))...)
end

# Patch only the original dense reverse replay. The surrounding permutation,
# alias copies and lower solve retain the installed baseline bodies.
function dense_finish(ex)
    original = deepcopy(ex)
    body = original.args[2].args
    expected = quote
        for (target, origin, multiplier) in Iterators.reverse(cache.operations)
            _compiled_row_operation!(source, origin, target, multiplier, operation)
        end
    end
    shape = strip_lines(expected.args[end])
    index = only(findall(x -> isequal(strip_lines(x), shape), body))
    baseline = body[index]
    body[index] = quote
        if Main.GroupedHistory.use(source) && operation === Val(:add)
            groups = Main.GroupedHistory.prepare!(cache)
            Main.GroupedHistory.replay!(source, cache.operations, groups, Val(false))
        else
            $baseline
        end
    end
    original
end

# The existing BTRAN groups are keyed by the forward target. A self-write
# already forms its own group, so other sources remain untouched within it.
@inline function replay_forward!(work, cache)
    groups = Main.GroupedHistory.prepare!(cache)
    ops = cache.operations
    for g in eachindex(groups)
        first_slot, target = groups[g]
        last_slot = g < length(groups) ? groups[g+1][1]-1 : length(ops)
        value = work[target]
        for k in first_slot:last_slot
            _, source, coefficient = ops[k]
            value += coefficient * work[source]
        end
        work[target] = value
    end
    work
end

@inline function replay_pair!(data, cache, pack, firstlane, secondlane)
    groups = Main.GroupedHistory.prepare!(cache)
    ops = cache.operations
    for g in eachindex(groups)
        first_slot, target = groups[g]
        last_slot = g < length(groups) ? groups[g+1][1]-1 : length(ops)
        value = data[target]
        a, b = firstlane(value), secondlane(value)
        for k in first_slot:last_slot
            _, source, coefficient = ops[k]
            other = data[source]
            a += coefficient * firstlane(other)
            b += coefficient * secondlane(other)
        end
        data[target] = pack(a,b)
    end
    data
end

end
