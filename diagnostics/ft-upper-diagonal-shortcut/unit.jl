using Test
include("upper.jl")

struct CountedWork
    entries::Vector{Float64}
    stores::Base.RefValue{Int}
end
function Base.setindex!(work::CountedWork, value, k)
    work.stores[] += 1
    work.entries[k] = value
end

@testset "Upper transpose diagonal certificate and zero stores" begin
    columns = [1, 2, 4]
    factor(safe, dirty) = (row_cache=(upper_prefix_safe=safe, upper_dirty=dirty, active_upper=columns),)
    @test UpperDiagonalShortcut.eligible(factor(true, false), columns)
    @test !UpperDiagonalShortcut.eligible(factor(false, false), columns)
    @test !UpperDiagonalShortcut.eligible(factor(true, true), columns)
    @test !UpperDiagonalShortcut.eligible(factor(true, false), copy(columns))

    diagonals = [1.0, -1.0, nextfloat(0.0), -nextfloat(0.0), floatmax(Float64)]
    work = CountedWork(zeros(length(diagonals)), Ref(0))
    for (i, diagonal) in enumerate(diagonals)
        UpperDiagonalShortcut.store_unreachable!(work, i, diagonal)
    end
    @test isequal(work.entries, copysign.(0.0, diagonals))
    @test work.stores[] == 2
end
