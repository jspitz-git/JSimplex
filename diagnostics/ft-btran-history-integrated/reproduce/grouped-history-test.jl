using Test
ENV["FT_SUPPORT_WORK"] = "1"
include("grouped-history.jl")
using .GroupedHistory: GroupIndex, extend!, replay!

function original!(v, ops, guard)
    for (i, (reader, writer, coefficient)) in enumerate(Iterators.reverse(ops))
        v[writer] += coefficient * v[reader]
        guard && !isfinite(v[writer]) && return i
    end
    0
end

mutable struct TestCache
    operations::Vector{Tuple{Int,Int,Float64}}
end

@testset "Group index ownership and reset" begin
    GroupedHistory.reset!()
    first = TestCache([(1,2,1.0), (1,3,2.0)])
    second = TestCache([(2,1,1.0), (3,1,1.0)])
    @test GroupedHistory.prepare!(first) == [(1,1)]
    @test GroupedHistory.prepare!(second) == [(1,2), (2,3)]
    @test GroupedHistory.prepare!(first) == [(1,1)]
    GroupedHistory.invalidate!(first)
    copyto!(first.operations, second.operations)
    @test GroupedHistory.prepare!(first) == [(1,2), (2,3)]
    @test GroupedHistory.report()["index_terms_scanned"] == 8
end

bits(v) = reinterpret(UInt64, v)
@testset "Reverse history with shared reads" begin
    cases = (
        (Float64[2,-0.0,3,4], Tuple{Int,Int,Float64}[]),
        (Float64[2,-0.0,3,4], [(1,2,-0.0),(1,2,1.0),(1,3,-0.25),(3,4,2.0)]),
        (Float64[2,-0.0,3,4], [(1,4,2.0),(1,1,-0.5),(1,2,3.0),(1,3,-0.25)]),
        (Float64[2,-0.0,3,4], [(1,2,1.0),(3,3,1.0),(3,3,-0.5),(3,4,2.0)]),
        (Float64[floatmax(),-0.0,3,4], [(1,3,2.0),(1,2,-2.0),(1,4,0.0)]),
        (Float64[Inf,-0.0,NaN,4], [(1,2,0.0),(1,3,1.0),(4,1,2.0)]),
    )
    for (source, full) in cases, check in (false,true)
        index = GroupIndex()
        ops = empty(full)
        for term in full
            push!(ops, term)
            extend!(index, ops)
        end
        extend!(index, ops)
        expected, got = copy(source), copy(source)
        @test replay!(got, ops, index.groups, Val(check)) == original!(expected, ops, check)
        @test bits(got) == bits(expected)
    end
    group = GroupIndex()
    ops = [(1,2,1.0),(1,2,1.0)]
    extend!(group, ops)
    @test length(group.groups) == 1
    push!(ops,(1,1,1.0),(1,2,1.0),(1,3,1.0))
    extend!(group, ops)
    @test group.groups == [(1,1),(3,1),(4,1)]
    empty!(ops)
    extend!(group, ops)
    @test isempty(group.groups)
end
