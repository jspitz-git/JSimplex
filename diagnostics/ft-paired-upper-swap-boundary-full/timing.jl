module SwapBoundaryTiming

const ARM = ENV["FT_SWAP_FULL_ARM"]
const ACTIVE = Ref(false)
const PREP_NS = Ref(UInt64(0))
const UPPER_NS = Ref(UInt64(0))
const SUPPORT_NS = Ref(UInt64(0))
const SUFFIX_NS = Ref(UInt64(0))
const BOUNDARY_NS = Ref(UInt64(0))
const CALLS = Ref(0)
const HITS = Ref(0)
const COLUMNS = Ref(0)
const FUSED_CALLS = Ref(0)
const FUSED_COLUMNS = Ref(0)
const UPDATES = Ref(0)
const SWAPS = Ref(0)
const GROWTH = Ref(0)

@inline function record!(counter,start)
    ACTIVE[] && (counter[] += time_ns()-start)
    return nothing
end

@inline function observe!(start,entered,ready,n,prefix)
    if ACTIVE[]
        UPPER_NS[] += time_ns()-entered
        PREP_NS[] += entered-start
        CALLS[] += 1
        HITS[] += ready
        COLUMNS[] += n
        FUSED_CALLS[] += prefix>0
        FUSED_COLUMNS[] += prefix
    end
    return nothing
end

@inline function updated!(f)
    if ACTIVE[]
        UPDATES[] += 1
        SWAPS[] += !isempty(last(f.updates).swapped_rows)
    end
    return nothing
end

function publication(ex,metric)
    edit = Main.SparseElimination.replace_checked
    ex = edit(ex, :(prefix = Main.PairedUpperFusion.shifted(f,first)), quote
        boundary_started = time_ns()
        prefix = Main.PairedUpperFusion.shifted(f,first)
        Main.SwapBoundaryTiming.record!(Main.SwapBoundaryTiming.BOUNDARY_NS,boundary_started)
        Main.SwapBoundaryTiming.updated!(f)
    end)
    ex = edit(ex, :(Main.PairedUpperFusion.publish_prefix!(prefix,last,order,c.diagonal)), quote
        boundary_started = time_ns()
        Main.PairedUpperFusion.publish_prefix!(prefix,last,order,c.diagonal)
        Main.SwapBoundaryTiming.record!(Main.SwapBoundaryTiming.BOUNDARY_NS,boundary_started)
        if Main.SwapBoundaryTiming.ACTIVE[]
            stop = Main.PairedUpperFusion.PREFIX[]
            limit = min(last,prefix+Main.PairedUpperFusion.GROW_LIMIT)
            Main.SwapBoundaryTiming.GROWTH[] += stop-prefix+(stop<limit)
        end
    end)
    body = ex.args[end].args
    i = if metric === :SUPPORT_NS
        only(findall(==(:(c.pending || return nothing)),body))+1
    else
        1
    end
    insert!(body,i,:(publication_started = time_ns()))
    finish = findlast(==(:(return nothing)),body)
    counter = Expr(:., :(Main.SwapBoundaryTiming), QuoteNode(metric))
    insert!(body,finish,:(Main.SwapBoundaryTiming.record!($counter,publication_started)))
    return ex
end

report() = Dict("arm"=>ARM,"calls"=>CALLS[],"cache_hits"=>HITS[],"columns"=>COLUMNS[],
    "fused_calls"=>FUSED_CALLS[],"fused_columns"=>FUSED_COLUMNS[],
    "prepare_ns"=>Int(PREP_NS[]),"upper_ns"=>Int(UPPER_NS[]),
    "support_ns"=>Int(SUPPORT_NS[]),"suffix_ns"=>Int(SUFFIX_NS[]),"boundary_ns"=>Int(BOUNDARY_NS[]),
    "growth_checks"=>GROWTH[],"boundary_updates"=>UPDATES[],"swap_updates"=>SWAPS[])

end
