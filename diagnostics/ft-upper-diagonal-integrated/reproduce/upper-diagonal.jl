module UpperDiagonalShortcut

const AUDIT = length(ARGS) >= 2 && ARGS[2] == "audit"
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

function reset!()
    CALLS[] = CHECKED[] = NEGATIVE[] = POSITIVE[] = 0
    return nothing
end

report() = Dict("audited" => AUDIT, "sparse_calls" => CALLS[], "checked_diagonals" => CHECKED[],
                "positive_stores_omitted" => POSITIVE[], "negative_stores_kept" => NEGATIVE[])

function sparse_upper(ex)
    edit = Main.SparseElimination.replace_checked
    loop = only(x for x in ex.args[2].args if Meta.isexpr(x, :for) && x.args[1] == :(j = columns))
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

function route_entry(ex)
    Meta.isexpr(ex, :module) && ex.args[2] === :SparseRoute || return ex
    body = ex.args[end].args
    i = only(findall(x -> Meta.isexpr(x, :function) && x.args[1] == :(upper!(f, rhs, columns, order)), body))
    body[i] = sparse_upper(body[i])
    return ex
end

function worker_entry(ex)
    if ex == :(include(ROUTE_PATH))
        return :(Base.include(Main.UpperDiagonalShortcut.route_entry, Main, ROUTE_PATH))
    elseif Meta.isexpr(ex, :function) && ex.args[1] == :(main())
        body = ex.args[2].args
        start = only(findall(==(:(fill!(FactoryCounts, 0))), body))
        insert!(body, start, :(Main.UpperDiagonalShortcut.reset!()))
        saved = findlast(==(:(persist(OUTPUT, d))), body)
        @assert !isnothing(saved)
        insert!(body, saved, :(d["upper_diagonal_shortcut"] = Main.UpperDiagonalShortcut.report()))
    end
    return ex
end

function sparse_elimination_entry(ex)
    Meta.isexpr(ex, :module) && ex.args[2] === :SparseElimination || return ex
    worker = only(x for x in ex.args[end].args if Meta.isexpr(x, :function) &&
                  x.args[1] == :(worker_entry(ex)))
    pushfirst!(worker.args[2].args, :(ex = Main.UpperDiagonalShortcut.worker_entry(ex)))
    return ex
end

function predecessor_entry(ex)
    if ex == :(include("sparse-elimination.jl"))
        path = joinpath(@__DIR__, "../../ft-sparse-elimination-integrated/reproduce/sparse-elimination.jl")
        return :(Base.include(Main.UpperDiagonalShortcut.sparse_elimination_entry, Main, $path))
    end
    return ex
end

end
