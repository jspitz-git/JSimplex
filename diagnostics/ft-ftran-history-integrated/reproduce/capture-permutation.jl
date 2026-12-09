module CapturePermutation

const AUDIT = get(ENV, "FT_SUPPORT_WORK", "0") == "1"
const COUNTS = zeros(Int, 2)
reset!() = fill!(COUNTS, 0)
report() = Dict("enabled" => true, "calls" => COUNTS[1], "entries" => COUNTS[2])

@inline function compatible(row, spike, work, upper, history)
    n = length(work)
    return length(row) == length(spike) == length(upper) == length(history) == n &&
           row !== spike && row !== work && spike !== work
end

@inline function available(f, rhs, order)
    c = f.joint
    return Main.SparseRoute.ENABLED[] && rhs isa Main.JS._UnitTransposeRHS{Float64} &&
           c.enabled && f.row_cache.upper_prefix_safe &&
           compatible(c.row, f.spike, f.work, order.order, f.row_cache.order)
end

function sync!(f, rhs, order)
    try
        return Main.JS._sync_triangular_rows!(f)
    catch
        # If synchronization throws, preserve the capture that preceded it.
        Main.ChainFT.capture!(f, rhs, order)
        rethrow()
    end
end

@inline function copy_both!(row, spike, work, upper, history)
    for i in eachindex(history)
        value = work[upper[i]]
        row[i] = value
        spike[history[i]] = value
    end
    return nothing
end

@inline function capture_and_permute!(f, rhs, order, cache)
    c = f.joint
    copy_both!(c.row, f.spike, f.work, order.order, cache.order)
    c.slot = rhs.row
    c.age = length(f.updates)
    c.valid = true
    Main.ChainFT.tally(:captures)
    Main.ChainFT.tally(:capture_values, length(c.row))
    if AUDIT
        COUNTS[1] += 1
        COUNTS[2] += length(c.row)
        if Main.BtranReuse.ACTIVE[]
            Main.BtranReuse.note("captures")
            Main.BtranReuse.note("captured_elements", length(c.row))
        end
    end
    return nothing
end

# Specialize only the nonempty-factor branch of the installed unit driver.
function unit_driver(original)
    ex = deepcopy(original)
    Main.signature(ex).args[1] = :_sr_unit_transpose!
    branch = only(s for s in ex.args[2].args if s isa Expr && s.head === :if &&
                  s.args[1] == :(isempty(factor.upper)))
    replaced = Ref(0)
    capture = :(Main.ChainFT.capture!(factor, source, order))
    finish = :(return _finish_triangular_transpose!(destination, factor, order))
    function visit(x)
        x isa Expr || return x
        if x.head === :block && filter(a -> !(a isa LineNumberNode), x.args) == Any[capture, finish]
            replaced[] += 1
            return quote
                if Main.CapturePermutation.available(factor, source, order)
                    factor.joint.valid = false
                    return _finish_triangular_transpose!(destination, factor, order, source)
                end
                $x
            end
        end
        Expr(x.head, map(visit, x.args)...)
    end
    branch.args[3] = visit(branch.args[3])
    @assert replaced[] == 1
    return ex
end

# Keep the dense finish's history, alias copy and lower solve verbatim.
function dense_finish(original)
    ex = deepcopy(original)
    sig = Main.signature(ex)
    sig.args[1] = :_sr_captured_finish!
    push!(sig.args, :capture_rhs)
    edits = zeros(Int, 2)
    function visit(x)
        x isa Expr || return x
        if x == :(_sync_triangular_rows!(factor))
            edits[1] += 1
            return :(Main.CapturePermutation.sync!(factor, capture_rhs, order))
        end
        if x.head === :for && x.args[1].args[2] == :(eachindex(cache.order))
            edits[2] += 1
            return :(Main.CapturePermutation.capture_and_permute!(factor, capture_rhs, order, cache))
        end
        Expr(x.head, map(visit, x.args)...)
    end
    ex.args[2] = visit(ex.args[2])
    @assert edits == [1, 1]
    return ex
end

end
