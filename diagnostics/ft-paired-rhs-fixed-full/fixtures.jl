include(joinpath(pwd(),"diagnostics/ft-paired-rhs-simd-integrated/reproduce/fixtures.jl"))
include("timing.jl")
function exercise!(v,base,a,b)
    expected=similar(v)
    flags=PairedRhs.prepare!(expected,base,a,b)
    used=TimedRhs.applied[]
    @test TimedRhs.prepare!(v,base,a,b)===flags
    @test reinterpret(UInt64,v)==reinterpret(UInt64,expected)
    want=TimedRhs.FIXED && !A.AUDIT && !base.divide_scaling && Sys.ARCH===:aarch64 &&
        a isa Vector{Float64} && b isa Vector{Float64} && base.scaling isa Vector{Float64}
    @test TimedRhs.applied[]-used==Int(want)
    @test (@allocated TimedRhs.prepare!(v,base,a,b))==0
end
@testset "Timed fixed and reference with signed zeros, nonfinite values, bounds and fallbacks" begin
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
        exercise!(v,base,randn(rng,n),randn(rng,n))
        exercise!(v,base,zeros(n),fill(-0.,n))
        exercise!(v,base,rand(rng,specials,n),rand(rng,specials,n))
        exercise!(v,base,collect(reinterpret(Float64,rand(rng,UInt64,n))),collect(reinterpret(Float64,rand(rng,UInt64,n))))
    end
    a=zeros(9)
    v=Vector{P.Lane}(undef,9)
    base=(;row_order=collect(1:9),scaling=ones(9),divide_scaling=false)
    exercise!(v,base,view(a,:),a)
    exercise!(v,merge(base,(;scaling=view(base.scaling,:))),a,a)
    @test_throws BoundsError TimedRhs.prepare!(v,base,a,zeros(8))
    @test_throws BoundsError TimedRhs.prepare!(v,base,zeros(8),a)
    @test_throws BoundsError TimedRhs.prepare!(v,merge(base,(;scaling=ones(8))),a,a)
    @test_throws BoundsError TimedRhs.prepare!(v,merge(base,(;row_order=collect(1:8))),a,a)
    for j in (0,-1,10,typemin(Int),typemax(Int))
        base.row_order[4]=j
        @test_throws BoundsError TimedRhs.prepare!(v,base,a,a)
    end
end
