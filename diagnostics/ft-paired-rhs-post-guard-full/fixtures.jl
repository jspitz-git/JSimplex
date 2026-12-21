include(joinpath(pwd(),"diagnostics/ft-paired-rhs-fixed-integrated/reproduce/fixtures.jl"))
include("timing.jl")
function exercise!(v,base,a,b)
    expected=similar(v)
    flags=PairedRhs.prepare!(expected,base,a,b)
    used=TimedRhs.applied[]
    @test TimedRhs.prepare!(v,base,a,b)===flags
    @test reinterpret(UInt64,v)==reinterpret(UInt64,expected)
    want=TimedRhs.POST && !A.AUDIT && !base.divide_scaling && Sys.ARCH===:aarch64 &&
        PairedRhsFixed.ready(v,base,a,b) && TimedRhs.sparse_input(a,b)
    @test TimedRhs.applied[]-used==Int(want)
    @test (@allocated TimedRhs.prepare!(v,base,a,b))==0
end
@testset "Timed post_guard and reference with signed zeros, nonfinite values, bounds and fallbacks" begin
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
@testset "Timed density threshold, changing scales, permutation bounds and short inputs" begin
    for n in (32767,32768,32769,343462)
        v=Vector{P.Lane}(undef,n)
        a=zeros(n); b=fill(-0.,n)
        base=(;row_order=reverse(collect(1:n)),scaling=ones(n),divide_scaling=false)
        a[1:20].=1.
        @test TimedRhs.sparse_input(a,b)==(n>=32768)
        exercise!(v,base,a,b)
        b[32]=nextfloat(0.)
        @test !TimedRhs.sparse_input(a,b)
        exercise!(v,base,a,b)
        fill!(a,0.)
        for k in (1,n÷2,n)
            for x in (0.,-0.,prevfloat(0.),nextfloat(0.),Inf,-Inf,NaN,floatmax())
                a[k]=x
                for sc in (-1.,-0.,0.5,2.,Inf,NaN)
                    base.scaling[k]=sc
                    exercise!(v,base,a,b)
                end
            end
            j=base.row_order[k]
            base.row_order[k]=n+1
            @test_throws BoundsError TimedRhs.prepare!(v,base,a,b)
            base.row_order[k]=j
        end
    end
end
