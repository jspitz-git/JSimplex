using Test
module PairedUpperFusion
function store!(result,dest,id,x,y)
    result[1][dest] = x
    result[2][dest] = y
    result[3][id] = x
    result[4][id] = y
end
end
module PackedPair
firstlane(x) = x[1]
secondlane(x) = x[2]
end
include("output.jl")
const S = SpanController
const C = SpanOutput

@testset "Window, skipped updates and reactivation" begin
    S.reset!()
    physical = collect(1:4096)
    destinations = copy(physical)
    order = (;order=physical)
    f = (;column_order=destinations, updates=NamedTuple[])
    for _ in 1:15
        @test !S.select!(4096)
        S.publish!(f,1)
        @test C.PUBLICATION[][2] == -1
    end
    @test S.select!(4096)
    @test C.maintain!(C.META,f,order) == 2
    @test C.maintain!(C.META,f,order) == 0
    @test (@allocated S.select!(4096)) == 0
    for (pivot, confirmed) in ((3,true),(17,false),(9,true))
        for p in (physical,destinations)
            push!(p,popat!(p,pivot))
        end
        push!(f.updates,(;pivot))
        confirmed && S.publish!(f,pivot)
        @test C.maintain!(C.META,f,order) == (confirmed ? 1 : 2)
        @test C.matches(C.META.spans,physical,destinations)
    end
    for _ in 1:8
        @test !S.select!(0) && S.WINDOW.enabled
    end
    @test !S.select!(0) && !S.WINDOW.enabled
    reverse!(destinations)
    @test all(!S.select!(4096) for _ in 1:15)
    @test S.select!(4096)
    @test C.maintain!(C.META,f,order) == 2
    @test C.matches(C.META.spans,physical,destinations)
    @test C.maintain!(C.META,f,(;order=reverse(physical))) == 2
    @test S.ON_COUNT[] == 2 && S.OFF_COUNT[] == 1
    S.reset!()
    @test !S.WINDOW.enabled && S.WINDOW.count == S.ON_COUNT[] == S.OFF_COUNT[] == 0
end

@testset "Short, exact and clipped spans, signed zeros and both work vectors" begin
    n = 64
    physical = vcat(9:15,1:8,16:64)
    dest = vcat(21:27,1:8,9:20,28:64)
    order = (;order=physical)
    spans = C.rebuild!(C.Span[],physical,dest)
    values = [(i%3 == 0 ? -0.0 : Float64(i), i%2 == 0 ? 0.0 : -i/3) for i in 1:n]
    diag = [iseven(i) ? -1.0 : i/7 for i in 1:n]
    for prefix in (1,7,8,14,15,16,24,63,64)
        actual = ntuple(_ -> fill(NaN,n),4)
        expected = deepcopy(actual)
        C.scalar_output!(values,dest,order,diag,expected,1,prefix)
        C.span_output!(values,dest,order,diag,actual,prefix,spans)
        @test all(reinterpret(UInt64,x)==reinterpret(UInt64,y) for (x,y) in zip(actual,expected))
        @test (@allocated C.span_output!(values,dest,order,diag,actual,prefix,spans)) == 0
    end
end
