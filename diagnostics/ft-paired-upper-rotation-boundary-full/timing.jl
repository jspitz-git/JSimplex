module BoundaryFullTiming

const ARM = ENV["FT_BOUNDARY_FULL_ARM"]
const CANDIDATE = ARM == "fused"
const K = Main.PairedSingletonCache
const M = Main.PairedUpperMaterialization
const P = Main.PackedPair
const B = Main.PairedUpperBoundary
const CALLS = Ref(0)
const HITS = Ref(0)
const COLUMNS = Ref(0)
const FUSED_CALLS = Ref(0)
const FUSED_COLUMNS = Ref(0)
const FIXTURES = Ref(0)
const PREP_NS = Ref(UInt64(0))
const UPPER_NS = Ref(UInt64(0))
const SUPPORT_NS = Ref(UInt64(0))
const SUFFIX_NS = Ref(UInt64(0))
const BOUNDARY_NS = Ref(UInt64(0))

@inline function record!(counter,start)
    B.ACTIVE[] && (counter[] += time_ns()-start)
    return nothing
end

function finish!(mode,data,f,columns,order,sx,sy,out,s,audit)
    start = time_ns()
    ready = K.prepare!(f,columns,order,data)
    entered = time_ns()
    prefix = CANDIDATE && ready && !audit ? B.PREFIX[] : 0
    if prefix > 0
        result = M.Output(out,s.tau,f.work,s.work)
        M.fused!(mode,data,f.upper,columns,order,sx,sy,K.CACHE.diagonal,f.column_order,prefix,result)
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
    if B.ACTIVE[]
        UPPER_NS[] += time_ns()-entered
        PREP_NS[] += entered-start
        CALLS[] += 1
        HITS[] += ready
        COLUMNS[] += length(columns)
        FUSED_CALLS[] += prefix > 0
        FUSED_COLUMNS[] += prefix
    end
    return nothing
end

# Common scopes for the original publications and their boundary additions.
# The separate clock includes only the two standalone candidate operations.
function timed_publication(ex,metric)
    edit = Main.SparseElimination.replace_checked
    if CANDIDATE
        ex = edit(ex, :(prefix = Main.PairedUpperBoundary.shifted(f,first)), quote
            boundary_started = time_ns()
            prefix = Main.PairedUpperBoundary.shifted(f,first)
            Main.BoundaryFullTiming.record!(Main.BoundaryFullTiming.BOUNDARY_NS,boundary_started)
        end)
        ex = edit(ex, :(Main.PairedUpperBoundary.publish_prefix!(prefix,first,last,order,c.diagonal)), quote
            boundary_started = time_ns()
            Main.PairedUpperBoundary.publish_prefix!(prefix,first,last,order,c.diagonal)
            Main.BoundaryFullTiming.record!(Main.BoundaryFullTiming.BOUNDARY_NS,boundary_started)
        end)
    end
    body = ex.args[end].args
    i = if metric === :SUPPORT_NS
        only(findall(==(:(c.pending || return nothing)),body))+1
    else
        1
    end
    insert!(body,i,:(publication_started = time_ns()))
    finish = findlast(==(:(return nothing)),body)
    counter = Expr(:., :(Main.BoundaryFullTiming), QuoteNode(metric))
    insert!(body,finish,:(Main.BoundaryFullTiming.record!($counter,publication_started)))
    return ex
end

function install!()
    @assert Sys.ARCH === :aarch64
    @assert ARM in ("reference","fused")
    @assert Main.DiagonalSuffixIntegration.INSTALLED[]
    diagnostics = joinpath(pwd(),"diagnostics")
    pair_path = joinpath(diagnostics,"ft-ftran-history-integrated/reproduce/paired.jl")
    if CANDIDATE
        B.install!()
        FIXTURES[] = B.FIXTURES[]
    else
        cache_path = joinpath(diagnostics,"ft-paired-upper-singleton-cache-integrated/reproduce/cache.jl")
        publish = B.method(cache_path,:publish!)
        Core.eval(K,timed_publication(publish,:SUPPORT_NS))
        suffix = B.method(Main.DiagonalSuffixIntegration.CACHE_SOURCE,:publish_suffix!)
        Core.eval(Main.DiagonalSuffixCache,timed_publication(suffix,:SUFFIX_NS))
        FIXTURES[] = Main.BoundaryProbe.check_fixtures!()
    end
    kernel = Main.PairedSingletonIntegration.kernel_definition(pair_path)
    main = only(x for x in kernel.args[end].args if Meta.isexpr(x,:if) &&
        x.args[1] == :(isnothing(order))).args[end].args
    first = only(findall(==(:(Main.PairedSingletonCache.upper!(mode,upper_data,f,columns,order,sx,sy))),main))
    last = only(findall(x -> Meta.isexpr(x,:for) && x.args[1] == :(column = 1:n),main))
    checks = filter(x -> !(x isa LineNumberNode), main[first+1:last-1])
    @assert checks == [:(A.AUDIT && check_bits(upper_data,f.work,s.work))]
    splice!(main,first:last,[:(Main.BoundaryFullTiming.finish!(mode,upper_data,f,columns,order,sx,sy,out,s,A.AUDIT))])
    Core.eval(P,kernel)
    return nothing
end

report() = Dict("arm"=>ARM,"calls"=>CALLS[],"cache_hits"=>HITS[],"columns"=>COLUMNS[],
    "fused_calls"=>FUSED_CALLS[],"fused_columns"=>FUSED_COLUMNS[],
    "fixtures"=>FIXTURES[],"prepare_ns"=>Int(PREP_NS[]),"upper_ns"=>Int(UPPER_NS[]),
    "support_ns"=>Int(SUPPORT_NS[]),"suffix_ns"=>Int(SUFFIX_NS[]),"boundary_ns"=>Int(BOUNDARY_NS[]),
    "growth_checks"=>B.GROWTH_CHECKS[],"rotation_updates"=>B.ROTATION[],
    "swap_limited_updates"=>B.SWAP_LIMITED[],"full_rebuilds"=>B.REBUILDS[])

end
