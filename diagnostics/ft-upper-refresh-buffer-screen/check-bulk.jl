using Test
include(joinpath(pwd(), "src/triangular_indices.jl"))
include("reuse.jl")
mutable struct Cache
    active_upper::Vector{Int}
    upper_dirty::Bool
    upper_dirty_from::Int
end
function fixture(data; capacity=length(data))
    n = length(data)
    order = UpperRowOrder(reverse(1:n) |> collect, reverse(1:n) |> collect)
    upper = [(indices=UpperRowIndices(order.order[rows], order), values=values) for (rows, values) in data]
    return (upper=upper, row_cache=Cache(sizehint!(Int[], capacity), true, 1))
end
@testset "First U refresh in owned storage" begin
    f = fixture([([1], [1.0]), ([1, 2], [0.0, -2.0]), ([3], [3.0]), ([4], [1.0])])
    cache = f.row_cache
    buffer = cache.active_upper.ref.mem
    signs = fill(true, 4)
    @test try_bulk!(f, signs)
    @test cache.active_upper == [2,3] && cache.active_upper.ref.mem === buffer
    @test signs == [false,false,true,false]
    @test !cache.upper_dirty && cache.upper_dirty_from == 5

    for bad in (([1], [2.0]), ([2], [-0.0]), (Int[], Float64[]))
        f = fixture([([1], [1.0]), bad])
        @test !try_bulk!(f, fill(false, 2))
        @test isempty(f.row_cache.active_upper) && f.row_cache.upper_dirty && f.row_cache.upper_dirty_from == 1
    end
    f = fixture([([1], [1.0]), ([2], [1.0])]; capacity=0)
    @test !try_bulk!(f, fill(true, 2))
    @test isempty(f.row_cache.active_upper) && f.row_cache.upper_dirty
end
