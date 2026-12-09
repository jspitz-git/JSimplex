module SparseElimination

const AUDIT = length(ARGS) >= 2 && ARGS[2] == "audit"
const PREFIX_ROWS = Ref(0)
const SUPPORT_ENTRIES = Ref(0)
const EMPTY_ROWS = Ref(0)
const SUPPORT_CALLS = Ref(0)

@inline function eligible(factor, cache)
    rows = factor.row_cache
    # A clean column index has already checked the diagonals. Finishing an
    # update can publish the finite flag before that diagonal check runs.
    return eltype(factor.spike) === Float64 && cache.valid && !rows.upper_dirty &&
           rows.upper_prefix_safe && Main.AdaptiveFtran.environment()
end

@inline function first_from_support(factor, pivot, last)
    # The moved row's incidence populated support and spike together. Support
    # uses stable column IDs, so read positions after the rotation.
    first = last
    for column in factor.support
        j = factor.positions[column]
        if pivot <= j < first && !iszero(factor.spike[j])
            first = j
        end
    end
    return first
end

function audit_first!(factor, pivot, first)
    PREFIX_ROWS[] += first - pivot
    SUPPORT_ENTRIES[] += length(factor.support)
    SUPPORT_CALLS[] += 1
    return nothing
end

function reset!()
    PREFIX_ROWS[] = SUPPORT_ENTRIES[] = EMPTY_ROWS[] = SUPPORT_CALLS[] = 0
    return nothing
end

report() = Dict("audited" => AUDIT, "support_calls" => SUPPORT_CALLS[],
                "prefix_rows" => PREFIX_ROWS[], "support_entries" => SUPPORT_ENTRIES[],
                "empty_rows" => EMPTY_ROWS[])

function replace_site(ex, old, new, hits)
    if ex == old
        hits[] += 1
        return new
    end
    return ex isa Expr ? Expr(ex.head, map(x -> replace_site(x, old, new, hits), ex.args)...) : ex
end

function replace_checked(ex, old, new, expected=1)
    hits = Ref(0)
    patched = replace_site(ex, old, new, hits)
    @assert hits[] == expected
    @assert isequal(replace_site(patched, new, old, hits), ex) && hits[] == 2expected
    return patched
end

function sparse_native(ex)
    ex = deepcopy(ex)
    body = ex.args[2].args
    loop = only(x for x in body if Meta.isexpr(x, :for) && x.args[1] == :(j = p:n))
    new = quote
        if diagonal_checked
            support_first = Main.SparseElimination.first_from_support(f, p, n)
            if Main.SparseElimination.AUDIT
                $loop
                @assert first == support_first
                Main.SparseElimination.audit_first!(f, p, support_first)
            end
            first = support_first
        else
            $loop
        end
    end
    ex = replace_checked(ex, loop, new)
    old_call = :(cached_eliminate!(cache, f, first, n))
    ex = replace_checked(ex, old_call, :(diagonal_checked ?
                         _skip_empty_eliminate!(cache, f, first, n) : $old_call))
    # Capture the validated state before _begin_upper_update! invalidates U.
    pushfirst!(ex.args[2].args, :(local diagonal_checked = Main.SparseElimination.eligible(f, cache)))
    return ex
end

function skip_empty(ex)
    sparse = deepcopy(ex)
    Main.signature(sparse).args[1] = :_skip_empty_eliminate!
    loop = only(x for x in sparse.args[2].args if Meta.isexpr(x, :for) && x.args[1] == :(j = first:last-1))
    # A zero numerator over a checked diagonal cannot swap or emit a history
    # term. Read the live spike here because elimination can create new terms.
    pushfirst!(loop.args[2].args, quote
        if iszero(f.spike[j])
            if Main.SparseElimination.AUDIT
                diagonal = JS._upper_diagonal(f.upper[j], j)
                @assert isfinite(diagonal) && !iszero(diagonal)
                Main.SparseElimination.EMPTY_ROWS[] += 1
            end
            continue
        end
    end)
    return Expr(:block, ex, sparse)
end

function native(ex)
    name = Main.signature(ex).args[1]
    name === :cached_eliminate! && return skip_empty(ex)
    name in (:cached_native_update!, :direct_cached_native_update!) && return sparse_native(ex)
    return ex
end

function transform_entry(ex)
    Meta.isexpr(ex, :function) && ex.args[1] == :(install_cached_kernels!()) || return ex
    return replace_checked(ex, :(Core.eval(ChainFT, Meta.parse(s))),
                           :(Core.eval(ChainFT, Main.SparseElimination.native(Meta.parse(s)))), 3)
end

function load_entry(ex)
    ex == :(include("transform.jl")) && return :(Base.include(Main.SparseElimination.transform_entry,
                                              Main, joinpath(KERNEL_DIR, "transform.jl")))
    return ex isa Expr ? Expr(ex.head, map(load_entry, ex.args)...) : ex
end

function spike_entry(ex)
    Meta.isexpr(ex, :function) && ex.args[1] == :(install_spike!()) || return ex
    return replace_checked(ex, :(Core.eval(ChainFT, native)),
                           :(Core.eval(ChainFT, Main.SparseElimination.native(native))))
end

function worker_entry(ex)
    if ex == :(load_kernel("load.jl"))
        return :(Base.include(Main.SparseElimination.load_entry, Main, joinpath(KERNEL_DIR, "load.jl")))
    elseif ex == :(load_kernel("spike.jl"))
        return :(Base.include(Main.SparseElimination.spike_entry, Main, joinpath(KERNEL_DIR, "spike.jl")))
    elseif Meta.isexpr(ex, :function) && ex.args[1] == :(main())
        body = ex.args[2].args
        i = only(findall(==(:(fill!(FactoryCounts, 0))), body))
        insert!(body, i, :(Main.SparseElimination.reset!()))
        saved = findlast(==(:(persist(OUTPUT, d))), body)
        @assert !isnothing(saved)
        insert!(body, saved, :(d["sparse_elimination"] = Main.SparseElimination.report()))
    elseif ex isa Expr && ex.head in (:block, :toplevel)
        return Expr(ex.head, map(worker_entry, ex.args)...)
    end
    return ex
end

function wrap_worker_include(ex)
    if Meta.isexpr(ex, :call) && length(ex.args) == 4 && ex.args[1] == :(Base.include) && ex.args[3] === :Main
        mapper = ex.args[2]
        ex.args[2] = :(x -> Main.SparseElimination.worker_entry($mapper(x)))
    elseif Meta.isexpr(ex, :block)
        return Expr(:block, map(wrap_worker_include, ex.args)...)
    end
    return ex
end

monitor_entry(ex) = wrap_worker_include(Main.SpikeRetention.monitor_entry(ex))

function alarm_entry(ex)
    ex = Main.SpikeRetention.alarm_entry(ex)
    if Meta.isexpr(ex, :call) && ex.args[1] == :(Base.include)
        ex.args[2] = :(x -> Main.SparseElimination.monitor_entry(Main.BtranAlarmWorker.monitor_entry(x)))
    end
    return ex
end

function monitor_loader(ex)
    if Meta.isexpr(ex, :call) && ex.args[1] == :(Base.include)
        mapper = ex.args[2]
        if mapper == :(SpikeRetention.monitor_entry)
            ex.args[2] = :(Main.SparseElimination.monitor_entry)
        elseif mapper == :(SpikeRetention.alarm_entry)
            ex.args[2] = :(Main.SparseElimination.alarm_entry)
        end
    elseif ex isa Expr && ex.head in (:if, :elseif, :block, :toplevel)
        return Expr(ex.head, map(monitor_loader, ex.args)...)
    end
    return ex
end

end
