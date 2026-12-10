using Test
include(joinpath(pwd(), "src/triangular_indices.jl"))

module JS
const FALLBACKS = Ref(0)
function _sign_cached_index!(f, signs)
    @assert f.row_cache.upper_dirty && f.row_cache.upper_dirty_from == 1
    @assert isempty(f.row_cache.active_upper)
    FALLBACKS[] += 1
    return f.row_cache.active_upper
end
end

ENV["FT_UPPER_BUFFER_STATS"] = "1"
include("upper-buffer.jl")

mutable struct Cache
    active_upper::Vector{Int}
    upper_dirty::Bool
    upper_dirty_from::Int
end
function fixture(data; capacity=0, dirty=true, first=1)
    n = length(data)
    reverse_order = collect(n:-1:1)
    order = UpperRowOrder(reverse_order, copy(reverse_order))
    upper = [(indices=UpperRowIndices(order.order[rows], order), values=values) for (rows, values) in data]
    return (upper=upper, row_cache=Cache(sizehint!(Int[], capacity), dirty, first), work=zeros(n))
end

@testset "First refresh reuses certified owned storage" begin
    source = [([1], [1.0]), ([1,2], [0.0,-2.0]), ([3], [3.0]), ([4], [1.0])]
    old = fixture(source; dirty=false, first=5)
    append!(old.row_cache.active_upper, 1:4)
    fresh = fixture(source)
    owned = old.row_cache.active_upper
    memory = owned.ref.mem
    UpperRefreshBuffer.adopt_index!(fresh, old)
    @test fresh.row_cache.active_upper === owned && isempty(owned)
    signs = fill(true, 4)
    @test UpperRefreshBuffer.first_index!(fresh, signs) == [2,3]
    @test fresh.row_cache.active_upper.ref.mem === memory
    @test signs == [false,false,true,false]
    @test !fresh.row_cache.upper_dirty && fresh.row_cache.upper_dirty_from == 5
    @test JS.FALLBACKS[] == 0
end

@testset "Original index builder handles rejected candidates" begin
    before = JS.FALLBACKS[]
    for bad in (([1], [2.0]), ([2], [-0.0]), (Int[], Float64[]))
        f = fixture([([1],[1.0]),bad]; capacity=2)
        @test UpperRefreshBuffer.first_index!(f, fill(false, 2)) === f.row_cache.active_upper
        @test isempty(f.row_cache.active_upper) && f.row_cache.upper_dirty && f.row_cache.upper_dirty_from == 1
    end
    f = fixture([([1],[1.0]),([2],[1.0])])
    @test UpperRefreshBuffer.first_index!(f, fill(false, 2)) === f.row_cache.active_upper
    @test JS.FALLBACKS[] == before + 4
end

@testset "Uncertified ownership shapes retain their storage" begin
    source = [([1],[1.0]),([2],[1.0])]
    old = fixture(source)
    push!(old.row_cache.active_upper, 1)
    fresh = fixture(source)
    owned = fresh.row_cache.active_upper
    UpperRefreshBuffer.adopt_index!(fresh, old)
    @test fresh.row_cache.active_upper === owned && old.row_cache.active_upper == [1]
    push!(old.row_cache.active_upper, 2)
    resized = fixture(source[1:1])
    UpperRefreshBuffer.adopt_index!(resized, old)
    @test isempty(resized.row_cache.active_upper) && old.row_cache.active_upper == [1,2]
    float32 = merge(old, (work=zeros(Float32, 2),))
    UpperRefreshBuffer.adopt_index!(fresh, float32)
    @test fresh.row_cache.active_upper === owned && old.row_cache.active_upper == [1,2]
end
