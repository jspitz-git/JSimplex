module UpperRefreshBuffer

const PREVIOUS = joinpath(dirname(dirname(@__DIR__)), "ft-upper-fresh-refresh-integrated/reproduce")
const STATS = ARGS[2] == "audit" || get(ENV, "FT_UPPER_BUFFER_STATS", "0") == "1"
const ADOPTIONS = Ref(0)
const BULK_REFRESHES = Ref(0)

# Caller has established the same fresh, certified state as FreshUpper.unsigned!.
# Use only the already-owned capacity. Any rejection leaves the
# dirty index empty so the integrated routine can perform its original rebuild.
function try_bulk!(f, signs)
    cache = f.row_cache
    columns = cache.active_upper
    n = length(f.upper)
    ref = columns.ref
    length(ref.mem) >= n && Core.memoryrefoffset(ref) <= length(ref.mem) - n + 1 || return false
    resize!(columns, n)
    used = 0
    for j in 1:n
        column = @inbounds f.upper[j]
        indices = column.indices
        if isempty(indices) || indices[end] != j
            empty!(columns)
            return false
        end
        diagonal = column.values[end]
        if iszero(diagonal)
            empty!(columns)
            return false
        end
        identity = length(indices) == 1 && column.values[1] == 1.0
        @inbounds signs[indices.ids[end]] = identity ? false : signbit(diagonal)
        if !identity
            used += 1
            @inbounds columns[used] = j
        end
    end
    resize!(columns, used)
    cache.upper_dirty = false
    cache.upper_dirty_from = n + 1
    return true
end

function try_adopt!(fresh, old)
    n = length(fresh.upper)
    cache = fresh.row_cache
    old_columns = old.row_cache.active_upper
    n > 0 && length(old.upper) == n && length(old_columns) == n &&
        cache.upper_dirty && cache.upper_dirty_from == 1 && isempty(cache.active_upper) || return false
    empty!(old_columns)
    cache.active_upper = old_columns
    return true
end

function first_index!(f, signs)
    if try_bulk!(f, signs)
        STATS && (BULK_REFRESHES[] += 1)
        return f.row_cache.active_upper
    end
    return Main.JS._sign_cached_index!(f, signs)
end

function adopt_index!(candidate, f)
    if eltype(f.work) === Float64 && try_adopt!(candidate, f)
        STATS && (ADOPTIONS[] += 1)
    end
    return nothing
end

function refactor_definition(path)
    mod = only(x for x in Meta.parseall(read(path, String)).args if Meta.isexpr(x, :module))
    refactor = only(x for x in mod.args[end].args if Meta.isexpr(x, :function) && x.args[1] == :(refactor!(f,B)))
    statements = refactor.args[2].args
    commit = only(findall(x -> Meta.isexpr(x, :for) && x.args[1] == :(name = fieldnames(typeof(f))), statements))
    # The fresh factor has already passed the original refactor checks. Transfer
    # the empty storage immediately before the existing in-place adoption.
    insert!(statements, commit, :(Main.UpperRefreshBuffer.adopt_index!(candidate, f)))
    return refactor
end

function install_refactor!()
    path = joinpath(Main.KERNEL_DIR, "reuse-slim.jl")
    Core.eval(Main.ReuseSlim, refactor_definition(path))
    return nothing
end

report() = Dict("counted" => STATS, "adoptions" => ADOPTIONS[],
                "bulk_refreshes" => BULK_REFRESHES[])

function worker(ex)
    if Meta.isexpr(ex, :function) && ex.args[1] == :(main())
        statements = ex.args[2].args
        start = only(findall(==(:(fill!(FactoryCounts, 0))), statements))
        STATS && insert!(statements, start, :(Main.UpperRefreshBuffer.ADOPTIONS[] =
            Main.UpperRefreshBuffer.BULK_REFRESHES[] = 0))
        finish = findlast(==(:(persist(OUTPUT, d))), statements)
        insert!(statements, finish, :(d["upper_refresh_buffer"] = Main.UpperRefreshBuffer.report()))
    elseif Meta.isexpr(ex, :try) && occursin("invokelatest(main)", string(ex.args[1]))
        statements = ex.args[1].args
        i = only(findall(==(:(Main.FreshUpper.install!())), statements))
        insert!(statements, i + 1, :(Main.UpperRefreshBuffer.install_refactor!()))
    end
    return ex
end

function fresh_entry(ex)
    Meta.isexpr(ex, :module) && ex.args[2] === :FreshUpper || return ex
    body = ex.args[end].args
    unsigned = only(x for x in body if Meta.isexpr(x, :function) && x.args[1] == :(unsigned!(f, c)))
    statements = unsigned.args[2].args
    i = only(findall(==(:(columns = Main.JS._sign_cached_index!(f, c.signs))), statements))
    statements[i] = :(columns = Main.UpperRefreshBuffer.first_index!(f, c.signs))
    mapper = only(x for x in body if Meta.isexpr(x, :function) && x.args[1] == :(worker(ex)))
    @assert last(mapper.args[2].args) == :(return ex)
    mapper.args[2].args[end] = :(return Main.UpperRefreshBuffer.worker(ex))
    return ex
end

function entry(ex)
    if ex == :(include("fresh-refresh.jl"))
        path = joinpath(PREVIOUS, "fresh-refresh.jl")
        return :(Base.include(Main.UpperRefreshBuffer.fresh_entry, Main, $path))
    end
    return ex
end

end
