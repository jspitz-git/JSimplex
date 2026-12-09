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
        STATS[4] += 1
    end
    old = INDEX.scanned
    ops = cache.operations
    before = length(ops) < old ? 0 : old
    groups = extend!(INDEX, ops)
    STATS[1] += 1
    STATS[2] += length(ops)
    STATS[3] += length(groups)
    STATS[5] += length(ops) - before
    STATS[6] = max(STATS[6], sizeof(groups.ref.mem))
    groups
end

function original_finish!(destination, f, order)
    STATS[7] += 1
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

function instrument_loop(ex, original, clock)
    sig = Main.signature(ex)
    sparse = sig.args[1] === :finish!
    work = sparse ? :(f.spike) : :source
    groups = gensym(:groups)
    result = gensym(:reject)
    construct = clock(:(Main.GroupedHistory.prepare!(cache)), :history_groups)
    use_groups = clock(:(Main.GroupedHistory.replay!($work, cache.operations, $groups, Val($sparse))),
                       :history_btran; work=:(length(cache.operations)))
    native = clock(original, :history_btran; work=:(length(cache.operations)))
    if sparse
        expected = quote
            for (target,origin,multiplier) in Iterators.reverse(cache.operations)
                history_scanned+=1
                f.spike[origin]+=multiplier*f.spike[target]
                if !isfinite(f.spike[origin])
                    note("history_nonfinite_replay");note("history_operations_scanned",history_scanned);c.active=false
                    return original_finish!(destination,f,order)
                end
            end
        end
        @assert isequal(strip_lines(original), strip_lines(expected.args[end]))
        return quote
            if Main.GroupedHistory.use($work)
                local $groups = $construct
                local $result = $use_groups
                if $result != 0
                    history_scanned = $result
                    note("history_nonfinite_replay")
                    note("history_operations_scanned",history_scanned)
                    c.active=false
                    return Main.GroupedHistory.original_finish!(destination,f,order)
                end
                history_scanned = length(cache.operations)
            else
                $native
            end
        end
    end
    expected = quote
        for (target,origin,multiplier) in Iterators.reverse(cache.operations)
            _compiled_row_operation!(source, origin, target, multiplier, operation)
        end
    end
    @assert isequal(strip_lines(original), strip_lines(expected.args[end]))
    quote
        if Main.GroupedHistory.use($work) && operation === Val(:add)
            local $groups = $construct
            $use_groups
        else
            $native
        end
    end
end

end
