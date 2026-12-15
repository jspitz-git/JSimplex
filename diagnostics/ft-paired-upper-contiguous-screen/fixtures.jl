using Random
using Test

include("spans.jl")
using .ContiguousSpans: Span, rebuild!, rotate!, matches

@testset "certified contiguous spans" begin
    rng = MersenneTwister(37)
    for n in (1, 7, 8, 41, 96), trial in 1:15
        physical = collect(1:n)
        destination = trial <= 5 ? copy(physical) : randperm(rng,n)
        spans = Span[]
        rebuild!(spans,physical,destination)
        @test matches(spans,physical,destination)
        for pivot in [1, n, rand(rng,1:n,50)...]
            push!(physical,popat!(physical,pivot))
            push!(destination,popat!(destination,pivot))
            @test rotate!(spans,pivot,physical[end],destination[end])
            @test matches(spans,physical,destination)
        end
        @test !rotate!(spans,n,0,0)
        @test matches(spans,physical,destination)
    end
end
