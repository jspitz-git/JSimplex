module PairedUpperFusion

const K = Main.PairedSingletonCache
const P = Main.PackedPair
const Original = Main.PairedUpperKernel

# Valid under the existing diagonal cache ownership, age and layout guards.
const PREFIX = Ref(0)
const GROW_LIMIT = 64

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
    PREFIX[] = rebuild_prefix!(diag,upper,columns,order)
    return diag
end

# With one certified lockstep rotation, every prior singleton stays a
# singleton at its shifted slot, except for the removed column. Any
# further changes to certificates are recorded by the existing cache.
@inline function shifted(f,first)
    update = last(f.updates)
    prefix = PREFIX[]
    if update.pivot == first && isempty(update.swapped_rows)
        return prefix - (first <= prefix)
    end
    return min(prefix,first-1)
end

@inline trim(prefix,j,d) = iszero(d) ? min(prefix,j-1) : prefix

function publish_prefix!(prefix,last,order,diag)
    limit = min(last,prefix+GROW_LIMIT)
    while prefix < limit
        iszero(diag[order.order[prefix+1]]) && break
        prefix += 1
    end
    PREFIX[] = prefix
    return nothing
end


struct Output
    out::Vector{Float64}
    tau::Vector{Float64}
    work::Vector{Float64}
    second_work::Vector{Float64}
end


@inline function store!(s::Output,dest,physical,x,y)
    s.out[dest] = x
    s.tau[dest] = y
    s.work[physical] = x
    s.second_work[physical] = y
    return nothing
end

function emit!(data,destinations,order,result,first,last)
    for column in first:last
        dest = destinations[column]
        physical = order.order[column]
        value = data[physical]
        store!(result,dest,physical,P.firstlane(value),P.secondlane(value))
    end
    return nothing
end


@inline function singleton!(data,id,d)
    values = data[id]
    data[id] = P.pack(P.firstlane(values)/d,P.secondlane(values)/d)
    return nothing
end

@inline function step!(mode,data,upper,j,id,d,order,sx,sy)
    if iszero(d)
        Original.physical!(mode,data,upper,(j,),order,sx,sy)
    else
        singleton!(data,id,d)
    end
    return nothing
end

function fused!(mode,data,upper,columns,order,sx,sy,cache,destinations,prefix,result)
    # Complete the original reverse solve for every other column.
    # No remaining column can scatter once this loop finishes.
    for slot in lastindex(columns):-1:(prefix+1)
        j = columns[slot]
        id = order.order[j]
        d = @inbounds cache[id]
        step!(mode,data,upper,j,id,d,order,sx,sy)
    end
    # The skipped initial run contains only certified singleton diagonals.
    # Divide with the original Float64 operations as each output is emitted.
    for column in 1:prefix
        dest = destinations[column]
        physical = order.order[column]
        value = data[physical]
        d = @inbounds cache[physical]
        x = P.firstlane(value)/d
        y = P.secondlane(value)/d
        store!(result,dest,physical,x,y)
    end
    return emit!(data,destinations,order,result,prefix+1,length(data))
end

function finish!(mode,data,f,columns,order,sx,sy,out,s,audit)
    ready = K.prepare!(f,columns,order,data)
    prefix = ready && !audit ? PREFIX[] : 0
    if prefix > 0
        result = Output(out,s.tau,f.work,s.work)
        fused!(mode,data,f.upper,columns,order,sx,sy,K.CACHE.diagonal,f.column_order,prefix,result)
    else
        if ready
            K.cached!(mode,data,f.upper,columns,order,sx,sy,K.CACHE.diagonal)
        else
            Main.PairedUpperKernel.physical!(mode,data,f.upper,columns,order,sx,sy)
        end
        audit && P.check_bits(data,f.work,s.work)
        for column in 1:length(data)
            dest = f.column_order[column]
            physical = order.order[column]
            val = data[physical]
            x = P.firstlane(val)
            y = P.secondlane(val)
            out[dest] = x
            s.tau[dest] = y
            f.work[physical] = x
            s.work[physical] = y
        end
    end
    return nothing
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
        :(Main.PairedUpperFusion.rebuild!(c.diagonal,f.upper,columns,order)))
    Core.eval(K,prepare)
    publish = method(cache_path,:publish!)
    accepted = only(x for x in publish.args[end].args if Meta.isexpr(x,:if))
    body = accepted.args[2].args
    i = only(findall(x -> Meta.isexpr(x,:for), body))
    insert!(body,i,:(prefix = Main.PairedUpperFusion.shifted(f,first)))
    publish = edit(publish, :(c.diagonal[id]=singleton(f.upper[j],id,order)), quote
        d = singleton(f.upper[j],id,order)
        c.diagonal[id] = d
        prefix = Main.PairedUpperFusion.trim(prefix,j,d)
    end)
    publish = edit(publish, :(c.valid=true), quote
        Main.PairedUpperFusion.publish_prefix!(prefix,last,order,c.diagonal)
        c.valid=true
    end)
    Core.eval(K,publish)

    publish_suffix = method(Main.DiagonalSuffixIntegration.CACHE_SOURCE,:publish_suffix!)
    accepted = only(x for x in publish_suffix.args[end].args if Meta.isexpr(x,:if) && x.args[1] == :accepted)
    body = accepted.args[2].args
    i = only(findall(x -> Meta.isexpr(x,:for), body))
    insert!(body,i,:(prefix = Main.PairedUpperFusion.shifted(f,first)))
    updated = edit(publish_suffix, :(c.diagonal[id] = K.singleton(f.upper[j], id, order)), quote
        d = K.singleton(f.upper[j],id,order)
        c.diagonal[id] = d
        prefix = Main.PairedUpperFusion.trim(prefix,j,d)
    end)
    updated = edit(updated, :(c.valid = true), quote
        Main.PairedUpperFusion.publish_prefix!(prefix,last,order,c.diagonal)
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
    splice!(main,first:last,[:(Main.PairedUpperFusion.finish!(mode,upper_data,f,columns,order,sx,sy,out,s,A.AUDIT))])
    Core.eval(P,kernel)
    return nothing
end

end
