module SupportRefresh

# The tracked update rotates columns and their physical diagonal rows in
# lockstep. Its setters mark affected stable column IDs in f.support.
# The replacement column is also verified explicitly, even if not marked.

# Audit repeats the original refresh from the same pre-state. Statistics
# alone are optional and do not replay work on the ordinary solver path.
const AUDIT = length(ARGS) >= 2 && ARGS[2] == "audit"
const STATS = AUDIT || get(ENV, "FT_SUPPORT_REFRESH_STATS", "0") == "1"
const FAST = Ref(0)
const CHECKS = Ref(0)
const SUFFIX = Ref(0)
const REJECTED = Ref(0)
const AUDITS = Ref(0)
const NATIVE_COMMITS = Ref(0)
const EXACT_COMMITS = Ref(0)

function reset!()
    FAST[] = CHECKS[] = SUFFIX[] = REJECTED[] = AUDITS[] = 0
    NATIVE_COMMITS[] = EXACT_COMMITS[] = 0
    return nothing
end

report() = Dict("enabled"=>true, "audited"=>AUDIT, "calls"=>FAST[], "checks"=>CHECKS[], "suffix_columns"=>SUFFIX[],
                "rejected"=>REJECTED[], "audits"=>AUDITS[], "native_commits"=>NATIVE_COMMITS[],
                "exact_commits"=>EXACT_COMMITS[])

@inline function clear!(c)
    c.support_age = -1
    c.support_first = 0
    return nothing
end

@inline function before_update!(f)
    c = get(Main.SparseRoute.STATES, f, nothing)
    isnothing(c) && return nothing
    clear!(c)
    rows = f.row_cache
    rows.upper_prefix_safe && !rows.upper_dirty && length(rows.active_upper) == length(f.upper) ||
        return nothing
    return c.owner == objectid(f) && c.sign_order === Main.JS._upper_order(f.upper) ? c : nothing
end

@inline function after_update!(f, c, first, kind)
    isnothing(c) && return nothing
    rows = f.row_cache
    rows.upper_prefix_safe && rows.upper_dirty && rows.upper_dirty_from == first && f.values_cache.valid ||
        return nothing
    c.support_age = length(f.updates)
    c.support_first = first
    if AUDIT
        kind === :native ? (NATIVE_COMMITS[] += 1) : (EXACT_COMMITS[] += 1)
    end
    return nothing
end

@inline function diagonal_ok(column, j)
    indices = column.indices
    isempty(indices) && return false
    indices[end] == j || return false
    d = column.values[end]
    return isfinite(d) && !iszero(d) && (length(indices) != 1 || d != 1.0)
end

@inline function store_sign!(signs, column)
    @inbounds signs[column.indices.ids[end]] = signbit(column.values[end])
    return nothing
end

@inline function check_support(f, first, last)
    diagonal_ok(f.upper[last], last) || return 0
    checked = 1
    for id in f.support
        j = f.positions[id]
        if first <= j < last
            diagonal_ok(f.upper[j], j) || return 0
            checked += 1
        end
    end
    return checked
end

function publish_signs!(f, signs, first, last)
    for id in f.support
        j = f.positions[id]
        if first <= j < last
            store_sign!(signs, f.upper[j])
        end
    end
    store_sign!(signs, f.upper[last])
    return nothing
end

function audit!(f, signs, first, old_signs)
    cache = f.row_cache
    candidate_signs = copy(signs)
    copyto!(signs, old_signs)
    cache.upper_dirty = true
    cache.upper_dirty_from = first
    expected = Main.JS._sign_cached_index!(f, signs)
    @assert expected == 1:length(f.upper) && cache.upper_prefix_safe
    @assert cache.upper_dirty_from == length(f.upper) + 1 && !cache.upper_dirty
    @assert signs == candidate_signs
    AUDITS[] += 1
    return nothing
end

function refresh!(f, c)
    rows = f.row_cache
    first = rows.upper_dirty_from
    last = length(f.upper)
    age = length(f.updates)
    values = f.values_cache
    eligible = c.support_age == age && c.support_first == first &&
               length(rows.active_upper) == last &&
               values.valid && values.age == age && values.upper_id == objectid(f.upper) &&
               length(f.support) + 1 <= (last - first + 1) ÷ 4
    clear!(c)
    if eligible
        checked = check_support(f, first, last)
        if checked > 0
            old_signs = AUDIT ? copy(c.signs) : nothing
            publish_signs!(f, c.signs, first, last)
            rows.upper_dirty = false
            rows.upper_dirty_from = last + 1
            AUDIT && audit!(f, c.signs, first, old_signs)
            if STATS
                FAST[] += 1
                CHECKS[] += checked
                SUFFIX[] += last - first + 1
            end
            return rows.active_upper
        end
        STATS && (REJECTED[] += 1)
    end
    return Main.JS._sign_cached_index!(f, c.signs)
end

function tracked_update(original, route)
    ex = deepcopy(original)
    body = ex.args[2].args
    first = only(findall(==(:(JS._begin_upper_update!(f,p))), body))
    last = only(findall(==(:(JS._finish_upper_update!(f))), body))
    @assert last == length(body) && first < last
    token = gensym(:upper_support)
    insert!(body, first, :(local $token = Main.SupportRefresh.before_update!(f)))
    push!(body, :(Main.SupportRefresh.after_update!(f, $token, p, $(QuoteNode(route)))), :f)
    @assert body[1:first-1] == original.args[2].args[1:first-1]
    @assert body[first+1:end-2] == original.args[2].args[first:end]
    return ex
end

function install_updates!()
    direct = Main.SparseElimination.sparse_native(Main.SPIKE_NATIVE[])
    exact = Main.BtranReuse.COMMIT_AST[]
    @assert Main.signature(direct).args[1] === :direct_cached_native_update!
    @assert Main.signature(exact).args[1] === :cached_exact_joint!
    Core.eval(Main.ChainFT, tracked_update(direct, :native))
    Core.eval(Main.ChainFT, tracked_update(exact, :exact))
    return nothing
end

function add_context(ex)
    Meta.isexpr(ex, :module) && ex.args[2] === :SparseRoute || return ex
    ex = Main.DiagonalSigns.route_entry(ex)
    @assert Meta.isexpr(ex, :toplevel)
    scope = only(e for e in ex.args if Meta.isexpr(e, :module) && e.args[2] === :SparseRoute)
    body = scope.args[end].args
    context = only(e for e in body if Meta.isexpr(e, :struct) && e.args[2] === :Context)
    append!(context.args[end].args, (:(support_age::Int), :(support_first::Int)))
    new_context = only(e for e in body if Meta.isexpr(e, :function) && e.args[1] == :(Context(f)))
    call = last(new_context.args[2].args)
    @assert Meta.isexpr(call, :call) && call.args[1] === :Context
    append!(call.args, (-1, 0))
    return ex
end

function worker_entry(ex)
    if Meta.isexpr(ex, :function) && ex.args[1] == :(main())
        body = ex.args[2].args
        start = only(findall(==(:(fill!(FactoryCounts, 0))), body))
        STATS && insert!(body, start, :(Main.SupportRefresh.reset!()))
        finish = findlast(==(:(persist(OUTPUT, d))), body)
        insert!(body, finish, :(d["support_refresh"] = Main.SupportRefresh.report()))
    elseif Meta.isexpr(ex, :try) && occursin("invokelatest(main)", string(ex.args[1]))
        start = ex.args[1]
        @assert Meta.isexpr(start, :block)
        install = :(IS_CANDIDATE && Main.SupportRefresh.install_updates!())
        any(==(install), start.args) || pushfirst!(start.args, install)
    elseif Meta.isexpr(ex, :toplevel)
        return Expr(:toplevel, map(worker_entry, ex.args)...)
    end
    return ex
end

function replace_once(ex, old, new)
    hits = Ref(0)
    function replace_site(e)
        if e == old
            hits[] += 1
            return new
        end
        return e isa Expr ? Expr(e.head, map(replace_site, e.args)...) : e
    end
    changed = replace_site(ex)
    @assert hits[] == 1 (old, hits[])
    return changed
end

function cache_entry(ex)
    Meta.isexpr(ex, :module) && ex.args[2] === :DiagonalSigns || return ex
    defs = ex.args[end].args
    worker = only(e for e in defs if Meta.isexpr(e, :function) && e.args[1] == :(worker_entry(ex)))
    @assert last(worker.args[2].args) == :(return ex)
    worker.args[2].args[end] = :(return Main.SupportRefresh.worker_entry(ex))

    dirty = only(e for e in defs if Meta.isexpr(e, :function) && e.args[1] == :(dirty!(f)))
    dirty.args[2] = replace_once(dirty.args[2],
        :(columns = Main.JS._sign_cached_index!(f, c.signs)),
        :(columns = Main.SupportRefresh.refresh!(f, c)))
    invalid = only(e for e in defs if Meta.isexpr(e, :macrocall) &&
                   Meta.isexpr(e.args[end], :function) && e.args[end].args[1] == :(invalidate!(c)))
    pushfirst!(invalid.args[end].args[2].args, :(Main.SupportRefresh.clear!(c)))

    mapper = only(e for e in defs if Meta.isexpr(e, :function) && e.args[1] == :(gaps_entry(ex)))
    mapper.args[2] = replace_once(mapper.args[2],
        :(return Main.DiagonalSigns.route_entry(ex)), :(return Main.SupportRefresh.add_context(ex)))

    return ex
end

function entry(ex)
    if ex == :(include("cache.jl"))
        path = joinpath(@__DIR__, "../../ft-upper-signs-full/reproduce/cache.jl")
        return :(Base.include(Main.SupportRefresh.cache_entry, Main, $path))
    end
    return ex
end

end
