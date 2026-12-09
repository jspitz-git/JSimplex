using Test

module JS
const REFERENCE_INPUTS = Tuple{Bool,Int,Bool,Vector{Int}}[]
function index!(f)
    rows = f.row_cache
    empty!(rows.active_upper)
    append!(rows.active_upper, eachindex(f.upper))
    rows.upper_prefix_safe &= all(!iszero, f.upper)
    rows.upper_dirty = false
    rows.upper_dirty_from = length(f.upper) + 1
    return rows.active_upper
end
function _sign_reference_index!(f)
    rows = f.row_cache
    push!(REFERENCE_INPUTS, (rows.upper_dirty, rows.upper_dirty_from, rows.upper_prefix_safe, copy(rows.active_upper)))
    return index!(f)
end
function _sign_cached_index!(f, signs)
    signs .= signbit.(f.upper)
    return index!(f)
end
end

module OrderUnbox
required_order(upper) = upper
end

module UpperDiagonalShortcut
eligible(f, columns) = f.row_cache.upper_prefix_safe && !f.row_cache.upper_dirty &&
                       columns === f.row_cache.active_upper
end

module DiagonalSigns
const REBUILDS = Ref(0)
function rebuild!(c, f, columns, order)
    REBUILDS[] += 1
    c.sign_order = order
    c.signs .= signbit.(f.upper)
    return c.signs
end
end

ENV["FT_FRESH_REFRESH_STATS"] = "1"
include("fresh-refresh.jl")

mutable struct RowCache
    active_upper::Vector{Int}
    upper_dirty::Bool
    upper_dirty_from::Int
    upper_prefix_safe::Bool
end
mutable struct Context
    owner::UInt
    n::Int
    signs::Vector{Bool}
    sign_order::Union{Nothing,Vector{Float64}}
    fresh_sign_order::Union{Nothing,Vector{Float64}}
end

function fixture(diagonal)
    f = (upper=diagonal, row_cache=RowCache(Int[], true, 1, true), updates=Int[])
    c = Context(objectid(f), length(diagonal), fill(true, length(diagonal)), nothing, nothing)
    return f, c
end

@testset "Fresh FT sign preparation and fallback" begin
    f, c = fixture([1.0, -2.0])
    columns = FreshUpper.unsigned!(f, c)
    @test columns == [1, 2]
    @test c.fresh_sign_order === f.upper
    @test c.sign_order === nothing
    @test FreshUpper.rebuild_or_use!(c, f, columns, f.upper) === c.signs
    @test c.signs == [false, true] && c.sign_order === f.upper
    @test c.fresh_sign_order === nothing
    @test DiagonalSigns.REBUILDS[] == 0

    f, c = fixture([1.0, 0.0])
    FreshUpper.unsigned!(f, c)
    @test last(JS.REFERENCE_INPUTS) == (true, 1, true, Int[])
    @test !f.row_cache.upper_prefix_safe && c.fresh_sign_order === nothing
    @test FreshUpper.REDO[] == 1

    f, c = fixture([1.0, -2.0])
    columns = FreshUpper.unsigned!(f, c)
    f.row_cache.upper_dirty = true
    FreshUpper.rebuild_or_use!(c, f, columns, f.upper)
    @test DiagonalSigns.REBUILDS[] == 1
    @test c.fresh_sign_order === nothing
end
