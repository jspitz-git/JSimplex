module UpperGaps

@inline slot_at_or_after(columns, logical, start) =
    searchsortedfirst(columns, logical, start, length(columns), Base.Order.Forward)

function gap_sweep(fast)
    statements = fast.args[2].args
    i = only(findall(x -> Meta.isexpr(x, :if) && x.args[1] == :(!c.upper[diagonal]), statements))
    initialize = Expr(:block, statements[1:i-1]...)
    arithmetic = Expr(:block, statements[i+1:end]...)
    zero_statements = filter(x -> !Meta.isexpr(x, :continue), statements[i].args[2].args)
    zero_loop = quote
        for slot in start:stop
            j = columns[slot]
            $initialize
            $(Expr(:block, zero_statements...))
        end
    end
    return quote
        @inbounds if length(c.uq) <= 128 && 64 * length(c.uq) <= length(columns)
            # The graph is complete. Its unique physical IDs can be sorted
            # in place since clearing the marks needs only their membership.
            positions = order.positions
            sort!(c.uq; by=id -> (@inbounds positions[id]), alg=Base.Sort.QuickSort)
            start = 1
            for id in c.uq
                logical = positions[id]
                slot = Main.UpperGaps.slot_at_or_after(columns, logical, start)
                stop = slot - 1
                $zero_loop
                start = slot
                # Reachable identity columns can be absent from active_upper.
                if slot <= length(columns) && columns[slot] == logical
                    j = logical
                    $initialize
                    $arithmetic
                    start += 1
                end
            end
            stop = length(columns)
            $zero_loop
        else
            $fast
        end
    end
end

function route_entry(ex)
    Meta.isexpr(ex, :module) && ex.args[2] === :SparseRoute || return ex
    upper = only(x for x in ex.args[end].args if Meta.isexpr(x, :function) &&
                 x.args[1] == :(upper!(f, rhs, columns, order)))
    condition = :(Main.UpperDiagonalShortcut.eligible(f, columns))
    guarded = only(x for x in upper.args[2].args if Meta.isexpr(x, :block) &&
                   any(e -> Meta.isexpr(e, :if) && e.args[1] == condition, x.args))
    branch = only(x for x in guarded.args if Meta.isexpr(x, :if) && x.args[1] == condition)
    fast = only(x for x in branch.args[2].args if Meta.isexpr(x, :for))
    branch.args[2] = Main.SparseElimination.replace_checked(branch.args[2], fast, gap_sweep(fast))
    return ex
end

function diagonal_entry(ex)
    Meta.isexpr(ex, :module) && ex.args[2] === :UpperDiagonalShortcut || return ex
    route = only(x for x in ex.args[end].args if Meta.isexpr(x, :function) &&
                 x.args[1] == :(route_entry(ex)))
    @assert last(route.args[2].args) == :(return ex)
    route.args[2].args[end] = :(return Main.UpperGaps.route_entry(ex))
    return ex
end

function predecessor_entry(ex)
    if ex == :(include("upper-diagonal.jl"))
        path = joinpath(@__DIR__, "../../ft-upper-diagonal-integrated/reproduce/upper-diagonal.jl")
        return :(Base.include(Main.UpperGaps.diagonal_entry, Main, $path))
    end
    return ex
end

end
