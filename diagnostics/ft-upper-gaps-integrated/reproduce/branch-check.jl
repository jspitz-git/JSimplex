# Reuse the audited fixtures and compare the actual integrated entry point.
function integrated_fixture(ex)
    if Meta.isexpr(ex, :function) && ex.args[1] == :(install())
        for e in ex.args[2].args
            e == :(Core.eval(Main, UpperSweep.variants!(UpperDiagonalShortcut.route_entry(ex)))) || continue
            e.args[end] = :(integrated_route(ex))
        end
    elseif Meta.isexpr(ex, :function) && ex.args[1] == :(test())
        for e in ex.args[2].args
            Meta.isexpr(e, :(=)) && e.args[1] === :methods || continue
            e.args[2] = :((SparseRoute.upper_reference!, SparseRoute.upper!))
        end
    elseif Meta.isexpr(ex, :function) && Meta.isexpr(ex.args[1], :call) &&
            ex.args[1].args[1] === :check_branch
        push!(ex.args[2].args, quote
            if contains_identity
                @test !issorted(selected; by=id -> order.positions[id])
                @test issorted(state.uq; by=id -> order.positions[id])
            end
        end)
    elseif ex == :(include("sweep.jl"))
        return quote
            include($(joinpath(@__DIR__, "../../ft-upper-sweep-search/sweep.jl")))
            include($(joinpath(@__DIR__, "upper-gaps.jl")))
        end
    end
    return ex
end

function integrated_route(ex)
    reference = UpperDiagonalShortcut.route_entry(ex)
    body = reference.args[end].args
    i = only(findall(e -> Meta.isexpr(e, :function) &&
                        e.args[1] == :(upper!(f, rhs, columns, order)), body))
    push!(body, UpperSweep.definition(body[i], :reference))
    UpperGaps.route_entry(reference)
end

Base.include(integrated_fixture, Main, joinpath(@__DIR__, "../../ft-upper-sweep-search/branch-check.jl"))
