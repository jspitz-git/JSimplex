module DiagonalSuffixProbe
const K = Main.PairedSingletonCache
const JS = Main.JS
const ACTIVE = Ref(false)
const CHECK_SUFFIX = parse(Int, ENV["FT_PAIRED_UPPER_LIMIT"]) > 0
const ORACLE = Float64[]
const CALLS = Ref(0)
const FULL = Ref(0)
const FULL_COLUMNS = Ref(0)
const SUFFIX = Ref(0)
const SUFFIX_COLUMNS = Ref(0)
const CHECKS = Ref(0)
const PREP_NS = Ref(UInt64(0))
const FULL_NS = Ref(UInt64(0))
const SUPPORT_NS = Ref(UInt64(0))
const DIRTY_NS = Ref(UInt64(0))
const SUFFIX_NS = Ref(UInt64(0))
const UPPER_NS = Ref(UInt64(0))

@inline stamp() = ACTIVE[] ? time_ns() : UInt64(0)

@inline function record!(counter, start)
    if ACTIVE[]
        counter[] += time_ns() - start
    end
    return nothing
end

function rebuild!(diag, upper, columns, order)
    start = stamp()
    K.rebuild!(diag, upper, columns, order)
    record!(FULL_NS, start)
    if ACTIVE[]
        FULL[] += 1
        FULL_COLUMNS[] += length(order.order)
    end
    return diag
end

@inline function prepare!(f, columns, order, data)
    start = stamp()
    ready = K.prepare!(f, columns, order, data)
    record!(PREP_NS, start)
    ACTIVE[] && (CALLS[] += 1)
    return ready
end

@inline function upper!(mode, data, f, columns, order, sx, sy)
    ready = prepare!(f, columns, order, data)
    start = stamp()
    if ready
        K.cached!(mode, data, f.upper, columns, order, sx, sy, K.CACHE.diagonal)
    else
        Main.PairedUpperKernel.physical!(mode, data, f.upper, columns, order, sx, sy)
    end
    record!(UPPER_NS, start)
    return nothing
end

# The old guard has already rejected the support route. Reuse the prefix
# only with the same consecutive age and the tracked update's proof.
@inline function eligible_for_suffix(f, context, first, last, age)
    c = K.CACHE
    c.pending || return false
    start = stamp()
    rows = f.row_cache
    values = f.values_cache
    order = context.sign_order
    eligible = 1 < first <= last && c.age + 1 == age && order !== nothing &&
        K.owns(c, f, order) && context.owner == objectid(f) &&
        rows.upper_prefix_safe && rows.upper_dirty && rows.upper_dirty_from == first &&
        context.support_age == age && context.support_first == first &&
        length(rows.active_upper) == length(c.diagonal) == length(order.order) == last &&
        values.valid && values.age == age && values.upper_id == objectid(f.upper)
    record!(SUFFIX_NS, start)
    return eligible
end

# Publish only after the original suffix scan has accepted all diagonals.
function publish_suffix!(f, columns, first, last, age)
    start = stamp()
    c = K.CACHE
    rows = f.row_cache
    order = JS._upper_order(f.upper)
    accepted = order !== nothing && K.owns(c, f, order) &&
        rows.upper_prefix_safe && !rows.upper_dirty && rows.upper_dirty_from == last + 1 &&
        columns === rows.active_upper && length(columns) == last
    if accepted
        for j in first:last
            id = order.order[j]
            c.diagonal[id] = K.singleton(f.upper[j], id, order)
        end
        c.age = age
        c.valid = true
    end
    record!(SUFFIX_NS, start)
    if accepted && ACTIVE[]
        SUFFIX[] += 1
        SUFFIX_COLUMNS[] += last - first + 1
        if CHECK_SUFFIX
            K.rebuild!(ORACLE, f.upper, columns, order)
            @assert reinterpret(UInt64, ORACLE) == reinterpret(UInt64, c.diagonal) (age, first)
            CHECKS[] += 1
        end
    end
    return nothing
end

function install!(candidate)
    census = Main.SingletonRebuildCensus
    diagnostics = joinpath(pwd(), "diagnostics")
    cache_path = joinpath(diagnostics, "ft-paired-upper-singleton-cache-integrated/reproduce/cache.jl")
    support_path = joinpath(diagnostics, "ft-upper-support-integrated/reproduce/support-refresh.jl")
    paired_path = joinpath(diagnostics, "ft-ftran-history-integrated/reproduce/paired.jl")
    methods = census.parsed(cache_path, :PairedSingletonCache)
    edit = Main.SparseElimination.replace_checked

    prepare = edit(census.getmethod(methods, :prepare!),
        :(rebuild!(c.diagonal,f.upper,columns,order)),
        :(Main.DiagonalSuffixProbe.rebuild!(c.diagonal,f.upper,columns,order)))
    Core.eval(K, prepare)

    publish = census.getmethod(methods, :publish!)
    body = publish.args[end].args
    i = only(findall(==(:(c.pending || return nothing)), body))
    insert!(body, i + 1, :(start = Main.DiagonalSuffixProbe.stamp()))
    insert!(body, findlast(==(:(return nothing)), body),
            :(Main.DiagonalSuffixProbe.record!(Main.DiagonalSuffixProbe.SUPPORT_NS, start)))
    Core.eval(K, publish)

    dirty = census.getmethod(methods, :dirty!)
    body = dirty.args[end].args
    pushfirst!(body, :(start = Main.DiagonalSuffixProbe.stamp()))
    i = only(findall(==(:(columns = Main.DiagonalSigns.dirty!(f))), body))
    insert!(body, i, :(Main.DiagonalSuffixProbe.record!(Main.DiagonalSuffixProbe.DIRTY_NS, start)))
    Core.eval(K, dirty)

    kernel = Main.PairedSingletonIntegration.kernel_definition(paired_path)
    kernel = edit(kernel,
        :(Main.PairedSingletonCache.upper!(mode,upper_data,f,columns,order,sx,sy)),
        :(Main.DiagonalSuffixProbe.upper!(mode,upper_data,f,columns,order,sx,sy)))
    Core.eval(Main.PackedPair, kernel)
    if candidate
        refresh = Main.PairedSingletonIntegration.support_definition(support_path)
        body = refresh.args[end].args
        i = only(findall(==(:(clear!(c))), body))
        insert!(body, i, :(use_suffix = !eligible &&
            Main.DiagonalSuffixProbe.eligible_for_suffix(f,c,first,last,age)))
        refresh = Main.SupportRefresh.replace_once(refresh,
            :(return Main.JS._sign_cached_index!(f,c.signs)), quote
                columns = Main.JS._sign_cached_index!(f,c.signs)
                use_suffix && Main.DiagonalSuffixProbe.publish_suffix!(f,columns,first,last,age)
                return columns
            end)
        Core.eval(Main.SupportRefresh, refresh)
    end
    return nothing
end

report() = Dict("calls"=>CALLS[], "full_builds"=>FULL[], "full_columns"=>FULL_COLUMNS[],
    "suffix_updates"=>SUFFIX[], "suffix_columns"=>SUFFIX_COLUMNS[], "oracle_checks"=>CHECKS[],
    "prepare_ns"=>Int(PREP_NS[]), "full_ns"=>Int(FULL_NS[]), "support_ns"=>Int(SUPPORT_NS[]),
    "dirty_ns"=>Int(DIRTY_NS[]), "suffix_ns"=>Int(SUFFIX_NS[]), "upper_ns"=>Int(UPPER_NS[]),
    "maintenance_ns"=>Int(PREP_NS[] + SUPPORT_NS[] + DIRTY_NS[] + SUFFIX_NS[]))
end
