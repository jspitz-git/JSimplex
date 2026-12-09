module DiagonalSigns

const AUDIT = length(ARGS) >= 2 && ARGS[2] == "audit"
const USES = Ref(0)
const REBUILDS = Ref(0)
const REUSED = Ref(0)
const DIRTY = Ref(0)
const INVALIDATED = Ref(0)
const CHECKED = Ref(0)

function reset!()
    USES[] = REBUILDS[] = REUSED[] = DIRTY[] = INVALIDATED[] = CHECKED[] = 0
    return nothing
end

report() = Dict("audited"=>AUDIT, "uses"=>USES[], "rebuilds"=>REBUILDS[],
                "reused_buffers"=>REUSED[], "dirty_refreshes"=>DIRTY[],
                "invalidations"=>INVALIDATED[], "checked_diagonals"=>CHECKED[])

function check!(c, f, order)
    @assert c.sign_order === order && length(c.signs) == length(f.work)
    for j in eachindex(f.upper)
        d = f.upper[j].values[end]
        @assert isfinite(d) && !iszero(d)
        @assert c.signs[order.order[j]] == signbit(d)
    end
    CHECKED[] += length(f.work)
    return nothing
end

@inline function invalidate!(c)
    AUDIT && c.sign_order !== nothing && (INVALIDATED[] += 1)
    c.sign_order = nothing
    return nothing
end

@noinline function rebuild!(c, f, columns, order)
    AUDIT && (REBUILDS[] += 1; REUSED[] += Int(length(c.signs) == c.n))
    # Publish only a complete template belonging to the certified order.
    c.sign_order = nothing
    signs = c.signs
    resize!(signs, c.n)
    fill!(signs, false)
    @inbounds for j in columns
        signs[order.order[j]] = signbit(f.upper[j].values[end])
    end
    c.sign_order = order
    AUDIT && check!(c, f, order)
    return signs
end

@inline function ready!(c, f, columns, order)
    AUDIT && (USES[] += 1)
    return c.sign_order === order ? c.signs : rebuild!(c, f, columns, order)
end

function dirty!(f)
    cache = f.row_cache
    c = get(Main.SparseRoute.STATES, f, nothing)
    if c === nothing || c.sign_order === nothing
        return Main.JS._sign_reference_index!(f)
    end
    order = Main.JS._upper_order(f.upper)
    if !cache.upper_prefix_safe || c.sign_order !== order || c.owner != objectid(f)
        invalidate!(c)
        return Main.JS._sign_reference_index!(f)
    end
    # The existing dirty bound includes every mutated column and rotation.
    # The validated prefix and its physical IDs therefore still match.
    columns = Main.JS._sign_cached_index!(f, c.signs)
    if !cache.upper_prefix_safe
        invalidate!(c)
    elseif AUDIT
        DIRTY[] += 1
        DIRTY[] % 257 == 0 && check!(c, f, order)
    end
    return columns
end

function install_index!(J, chain)
    path = joinpath(dirname(pathof(J)), "triangular_rows.jl")
    ex = only(e for e in Meta.parseall(read(path, String)).args if Meta.isexpr(e, :function) &&
              chain.signature(e).args[1] === :_dense_upper_columns)
    Main.UpperSigns.index_definition(ex, J, chain)
    @eval J function _dense_upper_columns(f::Main.ChainFT.Factor{Float64})
        cache = f.row_cache
        return cache.upper_dirty ? Main.DiagonalSigns.dirty!(f) : cache.active_upper
    end
    return nothing
end

function route_entry(ex)
    Meta.isexpr(ex, :module) && ex.args[2] === :SparseRoute || return ex
    body = ex.args[end].args
    context = only(e for e in body if Meta.isexpr(e, :struct) && e.args[2] === :Context)
    append!(context.args[end].args, [:(signs::Vector{Bool}), :(sign_order::Union{Nothing,JS.UpperRowOrder})])
    constructor = only(e for e in body if Meta.isexpr(e, :function) && e.args[1] == :(Context(f)))
    call = last(constructor.args[2].args)
    @assert Meta.isexpr(call, :call) && call.args[1] === :Context
    append!(call.args, [:(Bool[]), :nothing])
    invalidate = only(e for e in body if Meta.isexpr(e, :function) && e.args[1] == :(invalidate!(f)))
    i = only(findall(==(:(c.active = false)), invalidate.args[2].args))
    insert!(invalidate.args[2].args, i, :(Main.DiagonalSigns.invalidate!(c)))

    payload = only(e for e in body if Meta.isexpr(e, :function) && e.args[1] == :(payload(c)))
    payload.args[2].args[end] = :($(last(payload.args[2].args)) + sizeof(c.signs.ref.mem))
    upper = only(e for e in body if Meta.isexpr(e, :function) && e.args[1] == :(upper!(f, rhs, columns, order)))
    hits = Ref(0)
    Main.UpperSigns.map_gap(upper, part -> quote
        signs = Main.DiagonalSigns.ready!(c, f, columns, order)
        $(Main.UpperSigns.cached(part))
    end, hits)
    @assert hits[] == 1
    return Expr(:toplevel, ex, :(Main.DiagonalSigns.install_index!(JS, ChainFT)))
end

function worker_entry(ex)
    if Meta.isexpr(ex, :function) && ex.args[1] == :(main())
        body = ex.args[2].args
        start = only(findall(==(:(fill!(FactoryCounts, 0))), body))
        insert!(body, start, :(Main.DiagonalSigns.reset!()))
        finish = findlast(==(:(persist(OUTPUT, d))), body)
        insert!(body, finish, :(d["diagonal_signs"] = Main.DiagonalSigns.report()))
    end
    return ex
end

function diagonal_entry(ex)
    Meta.isexpr(ex, :module) && ex.args[2] === :UpperDiagonalShortcut || return ex
    worker = only(e for e in ex.args[end].args if Meta.isexpr(e, :function) &&
                  e.args[1] == :(worker_entry(ex)))
    @assert last(worker.args[2].args) == :(return ex)
    worker.args[2].args[end] = :(return Main.DiagonalSigns.worker_entry(ex))
    return ex
end

function upper_entry(ex)
    ex = Main.UpperGaps.predecessor_entry(ex)
    if Meta.isexpr(ex, :call) && length(ex.args) == 4 &&
            ex.args[1:2] == [:(Base.include), :(Main.UpperGaps.diagonal_entry)]
        ex.args[2] = :(e -> Main.DiagonalSigns.diagonal_entry(Main.UpperGaps.diagonal_entry(e)))
    end
    return ex
end

function gaps_entry(ex)
    Meta.isexpr(ex, :module) && ex.args[2] === :UpperGaps || return ex
    route = only(e for e in ex.args[end].args if Meta.isexpr(e, :function) &&
                 e.args[1] == :(route_entry(ex)))
    @assert last(route.args[2].args) == :(return ex)
    route.args[2].args[end] = :(return Main.DiagonalSigns.route_entry(ex))
    return ex
end

function entry(ex)
    if ex == :(include("upper-gaps.jl"))
        path = joinpath(@__DIR__, "../../ft-upper-gaps-integrated/reproduce/upper-gaps.jl")
        return :(Base.include(Main.DiagonalSigns.gaps_entry, Main, $path))
    elseif Meta.isexpr(ex, :call) && length(ex.args) == 4 &&
            ex.args[1:2] == [:(Base.include), :(UpperGaps.predecessor_entry)]
        ex.args[2] = :(Main.DiagonalSigns.upper_entry)
    end
    return ex
end

end
