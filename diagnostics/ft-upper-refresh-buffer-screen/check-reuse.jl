using Test
include(joinpath(pwd(), "src/triangular_indices.jl"))
include("reuse.jl")
mutable struct Cache
    active_upper::Vector{Int}
    upper_dirty::Bool
    upper_dirty_from::Int
end
fixture(n, cache) = (upper=Vector{Nothing}(nothing, n), row_cache=cache)
@testset "Adopt index storage after the refactor checks" begin
    previous = fixture(4, Cache([1, 2, 3, 4], false, 5))
    blank = fixture(4, Cache(Int[], true, 1))
    old = previous.row_cache.active_upper
    @test try_adopt!(blank, previous)
    @test blank.row_cache.active_upper === old && isempty(old)
    @test blank.row_cache.upper_dirty && blank.row_cache.upper_dirty_from == 1
    previous = fixture(4, Cache([1, 2, 3, 4], false, 5))
    resized = fixture(3, Cache(Int[], true, 1))
    @test !try_adopt!(resized, previous)
    @test previous.row_cache.active_upper == 1:4
    partial = fixture(4, Cache([1], false, 5))
    @test !try_adopt!(blank, partial)
    @test partial.row_cache.active_upper == [1]
end
