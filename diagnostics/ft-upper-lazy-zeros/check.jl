using Test

include("kernel.jl")

bits(x) = reinterpret(UInt64, x)

@testset "Signed zeros with stale physical scratch" begin
    work = [NaN, -0.0, NaN, 2.0, NaN]
    reached = Bool[false, true, false, true, false]
    signs = Bool[true, false, false, true, true]
    expected = [-0.0, -0.0, 0.0, 2.0, -0.0]
    @test bits([LazyUpper.value_at(work, reached, signs, i) for i in 1:5]) == bits(expected)
    upper = [3, 5, 2, 1, 4]
    history = [2, 5, 3, 1, 4]
    row = zeros(5)
    spike = zeros(5)
    LazyUpper.copy_both!(row, spike, work, upper, history, reached, signs)
    @test bits(row) == bits(expected[upper])
    @test bits(spike[history]) == bits(row)
    LazyUpper.materialize!(work, reached, signs)
    @test bits(work) == bits(expected)
end

@testset "Reached zero uses the computed sign" begin
    @test signbit(LazyUpper.value_at([-0.0], [true], [false], 1))
    @test !signbit(LazyUpper.value_at([0.0], [true], [true], 1))
end
