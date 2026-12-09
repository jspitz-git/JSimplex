using Test
include("cache.jl")

mutable struct TestContext
    n::Int
    signs::Vector{Bool}
    sign_order
end

fixture(values) = (upper=[(values=[x],) for x in values],)
@testset "One sign buffer follows the current factor" begin
    c = TestContext(4, Bool[], nothing)
    before = fixture([-2.0, 1.0, -3.0, 2.0])
    order = (order=[3, 1, 4, 2],)
    signs = DiagonalSigns.ready!(c, before, [1, 3, 4], order)
    @test signs == [false, false, true, true]
    @test c.sign_order === order
    @test DiagonalSigns.ready!(c, before, [1, 3, 4], order) === signs

    rebuilt = fixture([1.0, -7.0, 1.0, 2.0])
    DiagonalSigns.invalidate!(c)
    @test isnothing(c.sign_order)
    @test DiagonalSigns.ready!(c, rebuilt, [2, 4], order) === signs
    @test signs == [true, false, false, false]

    rotated = (order=[4, 3, 2, 1],)
    @test DiagonalSigns.ready!(c, rebuilt, [2, 4], rotated) === signs
    @test signs == [false, false, true, false]
    other = TestContext(4, Bool[], nothing)
    @test DiagonalSigns.ready!(other, before, [1, 3, 4], order) !== signs
    @test signs == [false, false, true, false]
end
