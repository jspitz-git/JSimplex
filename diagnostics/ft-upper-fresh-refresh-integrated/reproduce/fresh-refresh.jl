module FreshUpper

const ROOT = dirname(dirname(@__DIR__))
const AUDIT = ARGS[2] == "audit"
const STATS = AUDIT || get(ENV, "FT_FRESH_REFRESH_STATS", "0") == "1"
const BUILDS = Ref(0)
const REDO = Ref(0)
const USES = Ref(0)
const AUDITS = Ref(0)

@inline function eligible(f, c)
    c === nothing && return false
    n = length(f.upper)
    rows = f.row_cache
    return n > 0 && c.sign_order === nothing && c.owner == objectid(f) &&
           c.n == n && length(c.signs) == n && rows.upper_dirty &&
           rows.upper_dirty_from == 1 && rows.upper_prefix_safe &&
           isempty(rows.active_upper) && isempty(f.updates)
end

function reset_index!(rows)
    empty!(rows.active_upper)
    rows.upper_dirty = true
    rows.upper_dirty_from = 1
    rows.upper_prefix_safe = true
    return nothing
end

function check_equivalence!(f, signs, order, columns)
    rows = f.row_cache
    actual = copy(columns)
    reset_index!(rows)
    expected_columns = Main.JS._sign_reference_index!(f)
    @assert actual == expected_columns && rows.upper_prefix_safe
    @assert !rows.upper_dirty && rows.upper_dirty_from == length(f.upper) + 1
    expected_signs = falses(length(signs))
    for j in expected_columns
        expected_signs[order.order[j]] = signbit(f.upper[j].values[end])
    end
    @assert signs == expected_signs
    AUDITS[] += 1
    return nothing
end

function unsigned!(f, c)
    eligible(f, c) || return Main.JS._sign_reference_index!(f)
    order = Main.OrderUnbox.required_order(f.upper)
    rows = f.row_cache
    columns = Main.JS._sign_cached_index!(f, c.signs)
    if rows.upper_prefix_safe
        AUDIT && check_equivalence!(f, c.signs, order, columns)
    else
        # The fused pass started with an empty index and no usable signs.
        # Restore that state so the original fallback validates the factor.
        STATS && (REDO[] += 1)
        reset_index!(rows)
        columns = Main.JS._sign_reference_index!(f)
    end
    if rows.upper_prefix_safe
        c.fresh_sign_order = order
        STATS && (BUILDS[] += 1)
    end
    return columns
end

function rebuild_or_use!(c, f, columns, order)
    first = c.fresh_sign_order === order &&
            Main.UpperDiagonalShortcut.eligible(f, columns)
    c.fresh_sign_order = nothing
    if first
        c.sign_order = order
        AUDIT && Main.DiagonalSigns.check!(c, f, order)
        STATS && (USES[] += 1)
        return c.signs
    end
    return Main.DiagonalSigns.rebuild!(c, f, columns, order)
end

function install!()
    path = joinpath(ROOT, "ft-upper-signs-full/reproduce/cache.jl")
    mod = only(x for x in Meta.parseall(read(path, String)).args if Meta.isexpr(x, :module))
    Main.SupportRefresh.cache_entry(mod)
    body = mod.args[end].args
    edit = Main.SparseElimination.replace_checked
    dirty = only(x for x in body if Meta.isexpr(x, :function) && x.args[1] == :(dirty!(f)))
    # Any later dirty pass invalidates the combined result before it can
    # become eligible at the original first use of the sign array.
    statements = dirty.args[2].args
    i = only(findall(x -> Meta.isexpr(x, :if) &&
                         x.args[1] == :(c === nothing || c.sign_order === nothing), statements))
    statements[i] = edit(statements[i], :(return Main.JS._sign_reference_index!(f)),
                         :(return Main.FreshUpper.unsigned!(f, c)))
    insert!(statements, i, :(c !== nothing && (c.fresh_sign_order = nothing)))
    Core.eval(Main.DiagonalSigns, dirty)

    ready = only(x for x in body if Meta.isexpr(x, :macrocall) &&
        Meta.isexpr(x.args[end], :function) && x.args[end].args[1] == :(ready!(c, f, columns, order)))
    ready = edit(ready, :(rebuild!(c, f, columns, order)), :(Main.FreshUpper.rebuild_or_use!(c, f, columns, order)))
    Core.eval(Main.DiagonalSigns, ready)

    invalidate = only(x for x in body if Meta.isexpr(x, :macrocall) &&
        Meta.isexpr(x.args[end], :function) && x.args[end].args[1] == :(invalidate!(c)))
    pushfirst!(invalidate.args[end].args[2].args, :(c.fresh_sign_order = nothing))
    Core.eval(Main.DiagonalSigns, invalidate)
    return nothing
end

function report()
    return Dict("enabled" => true, "counted" => STATS, "builds" => BUILDS[],
                "uses" => USES[], "redo" => REDO[], "audits" => AUDITS[])
end

function worker(ex)
    if Meta.isexpr(ex, :function) && ex.args[1] == :(main())
        body = ex.args[2].args
        start = only(findall(==(:(fill!(FactoryCounts, 0))), body))
        STATS && insert!(body, start, :(Main.FreshUpper.BUILDS[] = Main.FreshUpper.USES[] =
            Main.FreshUpper.REDO[] = Main.FreshUpper.AUDITS[] = 0))
        finish = findlast(==(:(persist(OUTPUT, d))), body)
        insert!(body, finish, :(d["fresh_upper"] = Main.FreshUpper.report()))
    elseif Meta.isexpr(ex, :try) && occursin("invokelatest(main)", string(ex.args[1]))
        start = ex.args[1].args
        i = only(findall(==(:(IS_CANDIDATE && Main.SupportRefresh.install_updates!())), start))
        insert!(start, i + 1, :(Main.FreshUpper.install!()))
    end
    return ex
end

function add_context(ex)
    scope = only(e for e in ex.args if Meta.isexpr(e, :module) && e.args[2] === :SparseRoute)
    body = scope.args[end].args
    type = only(e for e in body if Meta.isexpr(e, :struct) && e.args[2] === :Context)
    push!(type.args[end].args, :(fresh_sign_order::Union{Nothing,JS.UpperRowOrder}))
    constructor = only(e for e in body if Meta.isexpr(e, :function) && e.args[1] == :(Context(f)))
    call = last(constructor.args[2].args)
    @assert Meta.isexpr(call, :call) && call.args[1] === :Context
    push!(call.args, :nothing)
    return ex
end

function wrap_support(ex)
    body = ex.args[end].args
    mapper = only(x for x in body if Meta.isexpr(x, :function) && x.args[1] == :(worker_entry(ex)))
    @assert last(mapper.args[2].args) == :(return Main.LazyLive.worker_entry(ex))
    mapper.args[2].args[end] = :(return Main.FreshUpper.worker(Main.LazyLive.worker_entry(ex)))
    context = only(x for x in body if Meta.isexpr(x, :function) && x.args[1] == :(add_context(ex)))
    @assert last(context.args[2].args) == :(return Main.LazyLive.route_entry(ex))
    context.args[2].args[end] = :(return Main.FreshUpper.add_context(Main.LazyLive.route_entry(ex)))
    return ex
end

function lazy_module(ex)
    Meta.isexpr(ex, :module) || return ex
    body = ex.args[end].args
    m = only(x for x in body if Meta.isexpr(x, :function) && x.args[1] == :(map_support(ex)))
    @assert last(m.args[2].args) == :(return ex)
    m.args[2].args[end] = :(return Main.FreshUpper.wrap_support(ex))
    return ex
end

function entry(ex)
    if ex == :(include("lazy-zeros.jl"))
        path = joinpath(ROOT, "ft-upper-lazy-zeros-integrated/reproduce/lazy-zeros.jl")
        return :(Base.include(Main.FreshUpper.lazy_module, Main, $path))
    end
    return ex
end

end

