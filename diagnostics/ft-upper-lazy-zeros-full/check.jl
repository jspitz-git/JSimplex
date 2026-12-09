using Test
include("../ft-upper-lazy-zeros/kernel.jl")

const expected = [-0.0, 3.0, 0.0]
const state = (upper=Bool[false, true, false], signs=Bool[true, false, false])
check_bits(work) = reinterpret(UInt64, work) == reinterpret(UInt64, expected)

include("recovery.jl")

@testset "Late replay and sync failure receive the complete U transpose vector" begin
    f = (work=[NaN, 3.0, NaN],)
    @test recover!(() -> check_bits(f.work), f, state)
    f = (work=[NaN, 3.0, NaN],)
    captured = Ref(false)
    @test_throws DomainError sync_with_capture!(() -> throw(DomainError(1)),
        () -> (captured[] = check_bits(f.work)), f, state)
    @test captured[]
end
