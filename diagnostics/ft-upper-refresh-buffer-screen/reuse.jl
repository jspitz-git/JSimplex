# Caller has established the same fresh, certified state as FreshUpper.unsigned!.
# Limit the experiment to the already-owned capacity. Any rejection leaves the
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
