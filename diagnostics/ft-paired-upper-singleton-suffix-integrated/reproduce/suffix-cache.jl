module DiagonalSuffixCache

const K = Main.PairedSingletonCache
const JS = Main.JS

# The old guard has already rejected the support route. Reuse the prefix
# only with the same consecutive age and the tracked update's proof.
@inline function eligible_for_suffix(f, context, first, last, age)
    c = K.CACHE
    c.pending || return false
    rows = f.row_cache
    values = f.values_cache
    order = context.sign_order
    eligible = 1 < first <= last && c.age + 1 == age && order !== nothing &&
        K.owns(c, f, order) && context.owner == objectid(f) &&
        rows.upper_prefix_safe && rows.upper_dirty && rows.upper_dirty_from == first &&
        context.support_age == age && context.support_first == first &&
        length(rows.active_upper) == length(c.diagonal) == length(order.order) == last &&
        values.valid && values.age == age && values.upper_id == objectid(f.upper)
    return eligible
end

# Publish only after the original suffix scan has accepted all diagonals.
function publish_suffix!(f, columns, first, last, age)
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
    return nothing
end

function refresh_definition(original)
    refresh = deepcopy(original)
    body = refresh.args[end].args
    i = only(findall(==(:(clear!(c))), body))
    insert!(body, i, :(use_suffix = !eligible &&
        Main.DiagonalSuffixCache.eligible_for_suffix(f,c,first,last,age)))
    return Main.SupportRefresh.replace_once(refresh,
        :(return Main.JS._sign_cached_index!(f,c.signs)), quote
            columns = Main.JS._sign_cached_index!(f,c.signs)
            use_suffix && Main.DiagonalSuffixCache.publish_suffix!(f,columns,first,last,age)
            return columns
        end)
end

function install!(path)
    original = Main.PairedSingletonIntegration.support_definition(path)
    Core.eval(Main.SupportRefresh, refresh_definition(original))
    return nothing
end

end
