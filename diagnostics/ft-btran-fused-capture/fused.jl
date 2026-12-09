module FusedCapture

const AUDIT = get(ENV, "FT_SUPPORT_WORK", "0") == "1"
const AUDIT_COUNT = zeros(Int, 2)
const INSTALLED = Set{Symbol}()

@inline function compatible(row, spike, work, upper, history)
    n = length(work)
    return length(row) == length(spike) == length(upper) == length(history) == n &&
           row !== spike && row !== work && spike !== work
end

@inline function copy_both!(row, spike, work, upper, history)
    for i in eachindex(history)
        value = work[upper[i]]
        row[i] = value
        spike[history[i]] = value
    end
    nothing
end

@inline function available(f, rhs, order)
    c = f.joint
    Main.SparseRoute.ENABLED[] && rhs isa Main.JS._UnitTransposeRHS{Float64} &&
        c.enabled && f.row_cache.upper_prefix_safe &&
        compatible(c.row, f.spike, f.work, order.order, f.row_cache.order)
end

function sync_for_capture!(f, rhs, order)
    try
        return Main.JS._sync_triangular_rows!(f)
    catch
        # The original capture took place before synchronization. Preserve it
        # if an exception prevents reaching the combined copy.
        Main.ChainFT.capture!(f, rhs, order)
        rethrow()
    end
end

@inline function publish!(f, rhs)
    c = f.joint
    c.slot = rhs.row
    c.age = length(f.updates)
    c.valid = true
    Main.ChainFT.tally(:captures)
    Main.ChainFT.tally(:capture_values, length(c.row))
    if AUDIT && Main.BtranReuse.ACTIVE[]
        AUDIT_COUNT[1] += 1
        AUDIT_COUNT[2] += length(c.row)
        Main.BtranReuse.note("captures")
        Main.BtranReuse.note("captured_elements", length(c.row))
    end
    nothing
end

# Rewrite only the two statements at the boundary between the unchanged
# upper solve and the existing capture/finish pair.
function transpose_driver(ex)
    changed = Ref(0)
    function visit(x)
        x isa Expr || return x
        if x.head === :block
            capture = :(Main.ChainFT.capture!(factor, source, order))
            finish = :(return _finish_triangular_transpose!(destination, factor, order))
            code = filter(x -> !(x isa LineNumberNode), x.args)
            if code == Any[capture, finish]
                changed[] += 1
                return quote
                    if Main.FusedCapture.available(factor, source, order)
                        factor.joint.valid = false
                        return _fc_finish_triangular_transpose!(destination, factor, order, source)
                    end
                    $x
                end
            end
        end
        Expr(x.head, map(visit, x.args)...)
    end
    # The same syntax appears in the empty-factor branch, where order is
    # nothing. Specialize only the branch with the stable order object.
    x = deepcopy(ex)
    branches = only(s for s in x.args[2].args if s isa Expr && s.head === :if &&
                    s.args[1] == :(isempty(factor.upper)))
    branches.args[3] = visit(branches.args[3])
    @assert changed[] == 1
    push!(INSTALLED, :transpose)
    x
end

function clone(ex, name)
    x = deepcopy(ex)
    sig = Main.signature(x)
    sig.args[1] = name
    push!(sig.args, :capture_rhs)
    x
end

is_call(x, name) = x isa Expr && x.head === :call && x.args[1] == name

function finish_clone(ex, name; sparse)
    changed = zeros(Int, 2)
    factor = sparse ? :f : :factor
    sync = sparse ? :(JS._sync_triangular_rows!) : :_sync_triangular_rows!
    function visit(x)
        x isa Expr || return x
        if is_call(x, sync)
            changed[1] += 1
            return :(Main.FusedCapture.sync_for_capture!($factor, capture_rhs, order))
        end
        if x.head === :block && length(x.args) == 2 && x.args[2] isa Expr && x.args[2].head === :try
            body = x.args[2].args[1]
            if body isa Expr && body.head === :for && body.args[1].args[2] == :(eachindex(cache.order))
                changed[2] += 1
                copy = :(Main.FusedCapture.copy_both!($factor.joint.row, $factor.spike,
                                                     $factor.work, order.order, cache.order))
                combined = Main.BtranStages.clock(copy, :fused_capture, :(length(cache.order)))
                return Expr(:block, combined, :(Main.FusedCapture.publish!($factor, capture_rhs)))
            end
        end
        Expr(x.head, map(visit, x.args)...)
    end
    x = Main.BtranStages.history(clone(ex, name); sparse)
    x.args[2] = visit(x.args[2])
    @assert changed == [1, 1]
    push!(INSTALLED, name)
    x
end

function reroute_calls(x, pairs)
    x isa Expr || return x
    if x.head === :call && haskey(pairs, x.args[1])
        return Expr(:call, pairs[x.args[1]], x.args[2:end]..., :capture_rhs)
    end
    Expr(x.head, map(a -> reroute_calls(a, pairs), x.args)...)
end

function route_method(ex, name)
    if name === :finish! || name === :_sr_saved_finish!
        sparse = name === :finish!
        extra = finish_clone(ex, sparse ? :_fc_finish! : :_fc_saved_finish!; sparse)
        return Expr(:block, Main.BtranStages.history(ex; sparse), extra)
    end
    if name === :_finish_triangular_transpose!
        extra = clone(ex, :_fc_finish_triangular_transpose!)
        routes = Dict(:(Main.SparseRoute.finish!) => :(Main.SparseRoute._fc_finish!),
                      :(Main.SparseRoute.original_finish!) => :(Main.SparseRoute._fc_original_finish!))
        extra.args[2] = reroute_calls(extra.args[2], routes)
        push!(INSTALLED, :routing)
        return Expr(:block, ex, extra)
    end
    nothing
end

function verify_install!()
    source = joinpath(dirname(@__DIR__), "ft-pair-layout-integrated/reproduce/route.jl")
    parsed = Meta.parseall(read(source, String))
    mod = only(x for x in parsed.args if x isa Expr && x.head === :module)
    original = only(x for x in mod.args[end].args
                    if Main.BtranStages.method_name(x) === :original_finish!)
    extra = clone(original, :_fc_original_finish!)
    extra.args[2] = reroute_calls(extra.args[2], Dict(:(JS._sr_saved_finish!) => :(JS._fc_saved_finish!)))
    # In audit mode the original work counters synchronize before entering
    # the finish body. This synchronization has the same exception behavior.
    function change_sync(x)
        is_call(x, :(JS._sync_triangular_rows!)) &&
            return :(Main.FusedCapture.sync_for_capture!(f, capture_rhs, order))
        x isa Expr ? Expr(x.head, map(change_sync, x.args)...) : x
    end
    extra.args[2] = change_sync(extra.args[2])
    Core.eval(Main.SparseRoute, extra)
    @assert INSTALLED == Set((:transpose, :routing, :_fc_finish!, :_fc_saved_finish!))
    if AUDIT
        atexit() do status
            if iszero(status) && AUDIT_COUNT[1] > 0
                Base.invokelatest(Main.persist, ARGS[4] * ".fusion.toml",
                                  Dict("calls" => AUDIT_COUNT[1], "entries" => AUDIT_COUNT[2]))
            end
        end
    end
    nothing
end

end
