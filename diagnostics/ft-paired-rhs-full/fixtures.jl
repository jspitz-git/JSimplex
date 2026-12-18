using Test,SparseArrays,Random
const DIR=joinpath(pwd(),"diagnostics/ft-paired-lower-integrated/reproduce")
include(joinpath(DIR,"fixtures.jl"))
module Trial
include("kernel.jl")
end
@testset "Seed, permutation, counts and signed zeros" begin
    rng=Xoshiro(17)
    vals=[0.,-0.,1.,-1.,Inf,-Inf,NaN,floatmax(),-floatmin(),nextfloat(0.),prevfloat(0.)]
    append!(vals,reinterpret(Float64,rand(rng,UInt64,20000)))
    for x in vals
        @test Trial.seed(x,Val(true))===Trial.seed(x,Val(false))
    end
    for divide in (false,true)
        n=length(vals)
        a=vals; b=reverse(a)
        base=(;row_order=randperm(rng,n),scaling=rand(rng,[1.,2.,-3.,0.5],n),divide_scaling=divide)
        data=Vector{P.Lane}(undef,n)
        want=similar(data)
        r=Trial.prepare!(want,base,a,b,Val(false))
        @test r===Trial.prepare!(data,base,a,b,Val(true))
        @test reinterpret(UInt64,data)==reinterpret(UInt64,want)
        @test_throws BoundsError Trial.prepare!(data,base,a,Float64[],Val(true))
    end
end
include("timing.jl")
function warm!(v,base,a,b)
    flags=TimedRhs.prepare!(v,base,a,b,Val(true))
    TimedRhs.check!(v,base,a,b,flags)
    @allocated TimedRhs.prepare!(v,base,a,b,Val(true))
end
@testset "Measured Float64 path and fallback" begin
    rng=Xoshiro(240)
    for n in (0,1,7,343462), divide in (true,false)
        v=Vector{P.Lane}(undef,n)
        a=randn(rng,n); b=randn(rng,n)
        for j in 1:4:n; a[j]=-0.0; end
        base=(;row_order=randperm(rng,n),scaling=rand(rng,[1.,2.,-3.,0.5],n),divide_scaling=divide)
        @test TimedRhs.eligible(Val(false),v,a,b)==!A.AUDIT
        @test !TimedRhs.eligible(Val(true),v,a,b)
        @test !TimedRhs.eligible(Val(false),v,view(a,:),b)
        @test !TimedRhs.eligible(Val(false),view(v,:),a,b)
        @test warm!(v,base,a,b)==0
    end
end
