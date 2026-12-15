using Test, Random

include(joinpath(pwd(),"diagnostics/ft-paired-upper-contiguous-screen/spans.jl"))
using .ContiguousSpans
isfile(joinpath(@__DIR__,"adaptive.jl")) && include("adaptive.jl")

@testset "Adaptive paired output" begin
    @test isdefined(Main,:AdaptiveSpans)
    if isdefined(Main,:AdaptiveSpans)
        A = Main.AdaptiveSpans
        w = A.Window()
        @test all(!A.observe!(w,65536) for _ in 1:15)
        A.reset!(w)
        @test all(!A.observe!(w,4096) for _ in 1:15)
        @test A.observe!(w,4096)
        @test all(A.observe!(w,0) for _ in 1:8) # exactly 2048 is still on
        @test !A.observe!(w,0)
        @test all(!A.observe!(w,4095) for _ in 1:16)
        @test A.observe!(w,4111) # 15 * 4095 + 4111
        @test all(A.observe!(w,2048) for _ in 1:16)
        @test !A.observe!(w,2047)
        A.reset!(w)
        @test !w.enabled && w.total == w.count == 0
        rng = Xoshiro(2346)
        history = Int[]
        expected = false
        for i in 1:5000
            prefix = i % 127 < 50 ? 0 : rand(rng,0:11000)
            push!(history,prefix)
            length(history) > 16 && popfirst!(history)
            expected = length(history)==16 && sum(history) >= (expected ? 2048 : 4096)*16
            @test A.observe!(w,prefix) == expected
            @test w.total == sum(history)
        end
        @test (@allocated A.observe!(w,0)) == 0
    end
end

# Only the metadata and rotation routines of the existing probe are called.
module PairedUpperFusion end
module PackedPair end
module PairedSingletonCache end
include(joinpath(pwd(),"diagnostics/ft-paired-upper-contiguous-screen/probe.jl"))
ENV["FT_CONTIGUOUS_FULL_ARM"]="candidate"
include(joinpath(pwd(),"diagnostics/ft-paired-upper-contiguous-full/timing.jl"))
isfile(joinpath(@__DIR__,"controller.jl")) && include("controller.jl")
@testset "Transitions and ownership" begin
    @test isdefined(Main,:SpanController)
    if isdefined(Main,:SpanController)
        S,T,C = SpanController, ContiguousFullTiming, ContiguousUpperProbe
        order = (order=collect(1:4096),)
        f = (column_order=copy(order.order), updates=NamedTuple[])
        T.ACTIVE[] = true
        S.reset!()
        for i in 1:15
            @test !S.select!(4096)
            S.publish!(f,1)
        end
        @test T.PUBLICATION_NS[] == 0
        @test S.select!(4096)
        S.prepare!(f,order,4096)
        @test T.REBUILDS[] == 1
        for perm in (order.order,f.column_order)
            push!(perm,popat!(perm,4))
        end
        push!(f.updates,(pivot=4,))
        S.publish!(f,4)
        @test S.select!(4096)
        S.prepare!(f,order,4096)
        @test T.ROTATIONS[] == 1
        @test C.matches(C.META.spans,order.order,f.column_order)
        @test all(!S.select!(0) for _ in 1:9)
        @test !S.WINDOW.enabled
        # Same owner and age after an off interval must still force a rebuild.
        reverse!(f.column_order)
        for i in 1:15
            @test !S.select!(4096)
        end
        @test S.select!(4096)
        S.prepare!(f,order,4096)
        @test T.REBUILDS[] == 2
        @test C.matches(C.META.spans,order.order,f.column_order)
        @test S.select!(4096)
        S.prepare!(f,(order=reverse(order.order),),4096)
        @test T.REBUILDS[] == 3
        @test C.matches(C.META.spans,reverse(order.order),f.column_order)
        @test S.report()["on"] == 2 && S.report()["off"] == 1
        S.reset!()
        @test !S.WINDOW.enabled && S.report()["on"] == 0
    end
end
