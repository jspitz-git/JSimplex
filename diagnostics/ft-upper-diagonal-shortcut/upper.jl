module UpperDiagonalShortcut

const ENABLED = get(ENV, "FT_UPPER_DIAGONAL_SHORTCUT", "0") == "1"
const AUDIT = get(ENV, "FT_UPPER_DIAGONAL_AUDIT", "0") == "1"
const CALLS = Ref(0)
const CHECKED = Ref(0)
const NEGATIVE = Ref(0)
const POSITIVE = Ref(0)

@inline function eligible(factor, columns)
    cache = factor.row_cache
    # The existing dirty suffix pass establishes the packed diagonal layout.
    return cache.upper_prefix_safe && !cache.upper_dirty && columns === cache.active_upper
end

@inline function store_unreachable!(work, i, diagonal)
    # Unit RHS preparation already wrote +0 before discovering reachability.
    if signbit(diagonal)
        work[i] = -0.0
    end
    return nothing
end

function audit_diagonal(expected, diagonal, physical_diagonal, ids)
    @assert !isempty(ids) && ids[end] == physical_diagonal
    @assert isfinite(diagonal) && !iszero(diagonal) && isequal(diagonal, expected)
    CHECKED[] += 1
    return nothing
end

function audit_zero(value, diagonal)
    @assert isequal(value, 0.0)
    if signbit(diagonal)
        NEGATIVE[] += 1
    else
        POSITIVE[] += 1
    end
    return nothing
end

function sparse_upper(ex)
    edit = Main.MediumBtranStages.edit
    loop = only(x for x in ex.args[2].args if Main.MediumBtranStages.is_loop(x, :(j = columns)))
    diagonal = :(d = JS._upper_diagonal(col, j))
    fast = edit(loop, diagonal, quote
        d = @inbounds col.values[end]
        if Main.UpperDiagonalShortcut.AUDIT
            Main.UpperDiagonalShortcut.audit_diagonal(JS._upper_diagonal(col, j), d, diagonal, col.indices.ids)
        end
    end)
    zero_store = :(f.work[diagonal] = copysign(0.0, d))
    fast = edit(fast, zero_store, quote
        if Main.UpperDiagonalShortcut.AUDIT
            Main.UpperDiagonalShortcut.audit_zero(f.work[diagonal], d)
        end
        Main.UpperDiagonalShortcut.store_unreachable!(f.work, diagonal, d)
    end)
    layout = only(x for x in fast.args[2].args if Meta.isexpr(x, :if) &&
                  x.args[1] == :(!isempty(ids) && ids[end] == diagonal))
    fast = edit(fast, layout, layout.args[2])
    return edit(ex, loop, quote
        if Main.UpperDiagonalShortcut.eligible(f, columns)
            Main.UpperDiagonalShortcut.AUDIT && (Main.UpperDiagonalShortcut.CALLS[] += 1)
            $fast
        else
            $loop
        end
    end)
end

function stage_source(ex)
    Meta.isexpr(ex, :module) && ex.args[2] === :MediumBtranStages || return ex
    ENABLED || return ex
    route = only(x for x in ex.args[end].args if Meta.isexpr(x, :function) && x.args[1] == :(ft_route(ex)))
    old = :(body[i] = edit(body[i], graph, wrap(graph, :bt_upper_graph; work=:edges)))
    new = quote
        $old
        body[i] = Main.UpperDiagonalShortcut.sparse_upper(body[i])
    end
    hits = Ref(0)
    function replace(x)
        if x == old
            hits[] += 1
            return new
        end
        return x isa Expr ? Expr(x.head, map(replace, x.args)...) : x
    end
    route.args[2] = replace(route.args[2])
    @assert hits[] == 1
    return ex
end

report() = Dict("enabled" => ENABLED, "audited" => AUDIT, "sparse_calls" => CALLS[],
                "checked_diagonals" => CHECKED[], "positive_stores_omitted" => POSITIVE[],
                "negative_stores_kept" => NEGATIVE[])

end
