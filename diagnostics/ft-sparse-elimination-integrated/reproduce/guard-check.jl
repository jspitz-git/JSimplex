# These checks run in the fully installed process, outside the solve timer.
include("worker.jl")
using Test

@testset "Previously validated FT diagonals" begin
    C, J, S = Main.ChainFT, Main.JS, Main.SparseElimination
    fresh(T) = C.Factor(Matrix{T}(Main.LinearAlgebra.I, 4, 4))
    for bad in (0.0, Inf, NaN)
        f = fresh(Float64)
        cache = f.values_cache
        J._dense_upper_columns(f)
        @test S.eligible(f, cache)
        J._begin_upper_update!(f, 2)
        C.cached_setvalue!(cache, f, 2, 2, bad)
        J._finish_upper_update!(f)
        @test f.row_cache.upper_dirty && !S.eligible(f, cache)
        J._dense_upper_columns(f)
        @test !f.row_cache.upper_dirty && !S.eligible(f, cache)
    end

    f = fresh(Float64)
    J._dense_upper_columns(f)
    Main.RowValues.invalidate!(f)
    @test !S.eligible(f, f.values_cache)
    f32 = fresh(Float32)
    J._dense_upper_columns(f32)
    @test !S.eligible(f32, f32.values_cache)

    append!(f.support, (f.column_order[4], f.column_order[2], f.column_order[3]))
    f.spike .= (0.0, -0.0, -2.0, 3.0)
    @test S.first_from_support(f, 1, 4) == 3
end
