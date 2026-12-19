include(joinpath(pwd(),"diagnostics/ft-paired-rhs-integrated/reproduce/fixtures.jl"))
include("simd.jl")
const S = PairedRhsSimd
@testset "Only matching packed Float64 vectors can use a shared index check" begin
    v=Vector{P.Lane}(undef,3)
    a=zeros(3)
    base=(;row_order=[3,1,2],scaling=ones(3),divide_scaling=false)
    @test S.ready(v,base,a,a)==!A.AUDIT
end

function check_inputs!(v,base,a,b,eligible)
    expected=similar(v)
    flags=PairedRhs.prepare!(expected,base,a,b)
    @test S.ready(v,base,a,b) == (eligible && !A.AUDIT)
    @test S.prepare!(v,base,a,b) === flags
    @test reinterpret(UInt64,v)==reinterpret(UInt64,expected)
    @test (@allocated S.prepare!(v,base,a,b))==0
end

@testset "Independent SIMD lanes, signed zero, finite checks, counts and fallback" begin
    rng=Xoshiro(240)
    specials=[0.,-0.,prevfloat(0.),nextfloat(0.),-floatmax(),floatmax(),Inf,-Inf,NaN]
    for x in specials,y in specials
        c,bad=S.reducepair(P.pack(x,y),S.Zero,S.Zero)
        @test (bad[1].value==0,bad[2].value==0)===(A.seed_safe(x),A.seed_safe(y))
        @test (Int(c[1].value),Int(c[2].value))===(Int(iszero(x)),Int(iszero(y)))
    end
    for n in (0,1,7,9,32769,343462), divide_scaling in (true,false)
        v=Vector{P.Lane}(undef,n)
        base=(;row_order=randperm(rng,n),scaling=rand(rng,[1.,2.,-3.,0.5],n),divide_scaling)
        check_inputs!(v,base,randn(rng,n),randn(rng,n),!divide_scaling)
        check_inputs!(v,base,zeros(n),fill(-0.,n),!divide_scaling)
        check_inputs!(v,base,rand(rng,specials,n),rand(rng,specials,n),!divide_scaling)
        check_inputs!(v,base,collect(reinterpret(Float64,rand(rng,UInt64,n))),
                       collect(reinterpret(Float64,rand(rng,UInt64,n))),!divide_scaling)
    end
    a=zeros(9)
    v=Vector{P.Lane}(undef,9)
    base=(;row_order=collect(1:9),scaling=ones(9),divide_scaling=false)
    check_inputs!(v,base,view(a,:),a,false)
    check_inputs!(v,base,a,view(a,:),false)
    check_inputs!(v,merge(base,(;scaling=view(base.scaling,:))),a,a,false)
    check_inputs!(v,merge(base,(;row_order=Int32.(base.row_order),)),a,a,false)
    check_inputs!(v,base,zeros(10),a,false)
    @test !S.ready(v,base,a,zeros(8))
    @test !S.ready(v,base,a,zeros(Float32,9))
    @test !S.ready(view(v,:),base,a,a)
    @test_throws BoundsError S.prepare!(v,base,a,zeros(8))
    @test_throws BoundsError S.prepare!(v,base,zeros(8),a)
    @test_throws BoundsError S.prepare!(v,merge(base,(;scaling=ones(8))),a,a)
    @test_throws BoundsError S.prepare!(v,merge(base,(;row_order=collect(1:8))),a,a)
    for j in (0,-1,10,typemin(Int),typemax(Int))
        base.row_order[4]=j
        @test_throws BoundsError S.prepare!(v,base,a,a)
    end
end
