include(joinpath(pwd(),"diagnostics/ft-paired-rhs-simd-integrated/reproduce/fixtures.jl"))
include("fixed.jl")

function check_fixed!(data,base,a,b,eligible)
    ref=similar(data)
    expected=PairedRhs.prepare!(ref,base,a,b)
    @test PairedRhsFixed.ready(data,base,a,b)==(eligible && Sys.ARCH===:aarch64 && !A.AUDIT)
    @test PairedRhsFixed.prepare!(data,base,a,b)===expected
    @test reinterpret(UInt64,data)==reinterpret(UInt64,ref)
    @test (@allocated PairedRhsFixed.prepare!(data,base,a,b))==0
end

function shifted(x,k)
    v=vcat(fill(first(x),k),x)
    start=pointer(v)
    deleteat!(v,1:k)
    @test pointer(v)==start+k*sizeof(eltype(v))
    v
end

@testset "Fixed pointers respect offsets, permuted bounds, signed zeros and fallback" begin
    rng=Xoshiro(240)
    specials=[0.,-0.,prevfloat(0.),nextfloat(0.),-floatmax(),floatmax(),Inf,-Inf,NaN]
    for n in (0,1,7,9,32769,343462), divide_scaling in (true,false)
        data=Vector{P.Lane}(undef,n)
        base=(;row_order=randperm(rng,n),scaling=rand(rng,[1.,2.,-3.,0.5],n),divide_scaling)
        check_fixed!(data,base,randn(rng,n),randn(rng,n),!divide_scaling)
        check_fixed!(data,base,zeros(n),fill(-0.,n),!divide_scaling)
        check_fixed!(data,base,rand(rng,specials,n),rand(rng,specials,n),!divide_scaling)
        check_fixed!(data,base,collect(reinterpret(Float64,rand(rng,UInt64,n))),
                    collect(reinterpret(Float64,rand(rng,UInt64,n))),!divide_scaling)
    end
    for n in (33,1024,343462)
        base=(;row_order=shifted(randperm(rng,n),5),scaling=shifted(rand(rng,n),3),divide_scaling=false)
        data=shifted(fill(P.pack(5.,6.),n),11)
        check_fixed!(data,base,shifted(randn(rng,n),7),shifted(fill(-0.,n),9),true)
    end
    a=zeros(9)
    data=Vector{P.Lane}(undef,9)
    base=(;row_order=collect(1:9),scaling=ones(9),divide_scaling=false)
    check_fixed!(data,base,view(a,:),a,false)
    check_fixed!(data,base,a,view(a,:),false)
    check_fixed!(data,merge(base,(;scaling=view(base.scaling,:))),a,a,false)
    check_fixed!(data,merge(base,(;row_order=Int32.(base.row_order),)),a,a,false)
    check_fixed!(data,base,zeros(10),a,false)
    @test !PairedRhsFixed.ready(data,base,a,zeros(Float32,9))
    @test !PairedRhsFixed.ready(view(data,:),base,a,a)
    @test_throws BoundsError PairedRhsFixed.prepare!(data,base,a,zeros(8))
    @test_throws BoundsError PairedRhsFixed.prepare!(data,base,zeros(8),a)
    @test_throws BoundsError PairedRhsFixed.prepare!(data,merge(base,(;scaling=ones(8))),a,a)
    @test_throws BoundsError PairedRhsFixed.prepare!(data,merge(base,(;row_order=collect(1:8))),a,a)
    for i in eachindex(a), j in (0,-1,10,typemin(Int),typemax(Int))
        base.row_order[i]=j
        @test_throws BoundsError PairedRhsFixed.prepare!(data,base,a,a)
        base.row_order[i]=i
    end
end
