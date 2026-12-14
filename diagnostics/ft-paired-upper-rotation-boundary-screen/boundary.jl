module PairedUpperBoundary

const K = Main.PairedSingletonCache
const M = Main.PairedUpperMaterialization
const P = Main.PackedPair
const ACTIVE = Ref(false)
const PREFIX = Ref(0)
const CUT = Ref(0)
const REBUILDS = Ref(0)
const SUPPORT = Ref(0)
const SUFFIX = Ref(0)
const SUFFIX_COLUMNS = Ref(0)
const GROWTH_CHECKS = Ref(0)
const ROTATION = Ref(0)
const SWAP_LIMITED = Ref(0)
const GROW_LIMIT = 64
const CALLS = Ref(0)
const HITS = Ref(0)
const TOTAL = Ref(0)
const PREFIX_TOTAL = Ref(0)
const CUT_TOTAL = Ref(0)
const FIXTURES = Ref(0)

@inline extend(prefix,j,d) = prefix + (j == prefix+1 && !iszero(d))

function rebuild_prefix!(diag,upper,columns,order)
    fill!(resize!(diag,length(order.order)),0.0)
    prefix = 0
    for j in columns
        id = order.order[j]
        d = K.singleton(upper[j],id,order)
        diag[id] = d
        prefix = extend(prefix,j,d)
    end
    return prefix
end

function rebuild!(diag,upper,columns,order)
    PREFIX[] = CUT[] = rebuild_prefix!(diag,upper,columns,order)
    ACTIVE[] && (REBUILDS[] += 1)
    return diag
end

# With one certified lockstep rotation, every prior singleton stays a
# singleton at its shifted slot, except for the removed column. Any
# further changes to certificates are recorded by the existing cache.
@inline function shifted(f,first)
    update = last(f.updates)
    prefix = PREFIX[]
    if update.pivot == first && isempty(update.swapped_rows)
        ACTIVE[] && (ROTATION[] += 1)
        return prefix - (first <= prefix)
    end
    ACTIVE[] && (SWAP_LIMITED[] += 1)
    return min(prefix,first-1)
end

@inline trim(prefix,j,d) = iszero(d) ? min(prefix,j-1) : prefix

function publish_prefix!(prefix,first,last,order,diag)
    checks = 0
    limit = min(last,prefix+GROW_LIMIT)
    while prefix < limit
        checks += 1
        iszero(diag[order.order[prefix+1]]) && break
        prefix += 1
    end
    PREFIX[] = prefix
    CUT[] = min(CUT[],first-1)
    ACTIVE[] && (GROWTH_CHECKS[] += checks)
    return nothing
end

function finish!(mode,data,f,columns,order,sx,sy,out,s,audit)
    ready = K.prepare!(f,columns,order,data)
    result = M.Output(out,s.tau,f.work,s.work)
    if ACTIVE[]
        call = (CALLS[] += 1)
        HITS[] += ready
        TOTAL[] += length(columns)
        if ready
            PREFIX_TOTAL[] += PREFIX[]
            CUT_TOTAL[] += CUT[]
            (call-1) % 247 == 0 && Main.BoundaryProbe.sample!(mode,data,f,columns,order,sx,sy,call)
        end
    end

    # Keep the original in-solver audit, exceptional path and layout.
    if ready && !audit && PREFIX[] > 0
        return M.fused!(mode,data,f.upper,columns,order,sx,sy,K.CACHE.diagonal,f.column_order,PREFIX[],result)
    end
    if ready
        K.cached!(mode,data,f.upper,columns,order,sx,sy,K.CACHE.diagonal)
    else
        Main.PairedUpperKernel.physical!(mode,data,f.upper,columns,order,sx,sy)
    end
    audit && P.check_bits(data,f.work,s.work)
    return M.emit!(data,f.column_order,order,result,1,length(data))
end

function method(path,name)
    mod = only(x for x in Meta.parseall(read(path,String)).args if Meta.isexpr(x,:module))
    return only(x for x in mod.args[end].args if Meta.isexpr(x,:function) && x.args[1].args[1] === name)
end

function install!()
    @assert Main.DiagonalSuffixIntegration.INSTALLED[]
    diagnostics = joinpath(pwd(),"diagnostics")
    cache_path = joinpath(diagnostics,"ft-paired-upper-singleton-cache-integrated/reproduce/cache.jl")
    pair_path = joinpath(diagnostics,"ft-ftran-history-integrated/reproduce/paired.jl")
    edit = Main.SparseElimination.replace_checked
    prepare = edit(method(cache_path,:prepare!),
        :(rebuild!(c.diagonal,f.upper,columns,order)),
        :(Main.PairedUpperBoundary.rebuild!(c.diagonal,f.upper,columns,order)))
    Core.eval(K,prepare)
    publish = method(cache_path,:publish!)
    accepted = only(x for x in publish.args[end].args if Meta.isexpr(x,:if))
    body = accepted.args[2].args
    i = only(findall(x -> Meta.isexpr(x,:for), body))
    insert!(body,i,:(prefix = Main.PairedUpperBoundary.shifted(f,first)))
    publish = edit(publish, :(c.diagonal[id]=singleton(f.upper[j],id,order)), quote
        d = singleton(f.upper[j],id,order)
        c.diagonal[id] = d
        prefix = Main.PairedUpperBoundary.trim(prefix,j,d)
    end)
    publish = edit(publish, :(c.valid=true), quote
        Main.PairedUpperBoundary.publish_prefix!(prefix,first,last,order,c.diagonal)
        Main.PairedUpperBoundary.ACTIVE[] && (Main.PairedUpperBoundary.SUPPORT[] += 1)
        c.valid=true
    end)
    Core.eval(K,publish)

    publish_suffix = method(Main.DiagonalSuffixIntegration.CACHE_SOURCE,:publish_suffix!)
    accepted = only(x for x in publish_suffix.args[end].args if Meta.isexpr(x,:if) && x.args[1] == :accepted)
    body = accepted.args[2].args
    i = only(findall(x -> Meta.isexpr(x,:for), body))
    insert!(body,i,:(prefix = Main.PairedUpperBoundary.shifted(f,first)))
    updated = edit(publish_suffix, :(c.diagonal[id] = K.singleton(f.upper[j], id, order)), quote
        d = K.singleton(f.upper[j],id,order)
        c.diagonal[id] = d
        prefix = Main.PairedUpperBoundary.trim(prefix,j,d)
    end)
    updated = edit(updated, :(c.valid = true), quote
        Main.PairedUpperBoundary.publish_prefix!(prefix,first,last,order,c.diagonal)
        if Main.PairedUpperBoundary.ACTIVE[]
            Main.PairedUpperBoundary.SUFFIX[] += 1
            Main.PairedUpperBoundary.SUFFIX_COLUMNS[] += last-first+1
        end
        c.valid = true
    end)
    Core.eval(Main.DiagonalSuffixCache,updated)

    kernel = Main.PairedSingletonIntegration.kernel_definition(pair_path)
    main = only(x for x in kernel.args[end].args if Meta.isexpr(x,:if) &&
        x.args[1] == :(isnothing(order))).args[end].args
    first = only(findall(==(:(Main.PairedSingletonCache.upper!(mode,upper_data,f,columns,order,sx,sy))),main))
    last = only(findall(x -> Meta.isexpr(x,:for) && x.args[1] == :(column = 1:n),main))
    checks = filter(x -> !(x isa LineNumberNode), main[first+1:last-1])
    @assert checks == [:(A.AUDIT && check_bits(upper_data,f.work,s.work))]
    splice!(main,first:last,[:(Main.PairedUpperBoundary.finish!(mode,upper_data,f,columns,order,sx,sy,out,s,A.AUDIT))])
    Core.eval(P,kernel)
    FIXTURES[] = Main.BoundaryProbe.check_fixtures!()
    return nothing
end

report() = Dict("calls"=>CALLS[],"cache_hits"=>HITS[],"columns"=>TOTAL[],
    "prefix_columns"=>PREFIX_TOTAL[],"conservative_columns"=>CUT_TOTAL[],
    "full_rebuilds"=>REBUILDS[],"support_refreshes"=>SUPPORT[],
    "suffix_refreshes"=>SUFFIX[],"suffix_columns"=>SUFFIX_COLUMNS[],
    "growth_checks"=>GROWTH_CHECKS[],"rotation_updates"=>ROTATION[],
    "swap_limited_updates"=>SWAP_LIMITED[],
    "fixtures"=>FIXTURES[],"repeats"=>Main.BoundaryProbe.REPEATS,
    "samples"=>Main.BoundaryProbe.SAMPLES)

end
