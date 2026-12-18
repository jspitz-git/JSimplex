using Test, Random
include(joinpath(pwd(),"diagnostics/ft-paired-lower-integrated/reproduce/fixtures.jl"))
include("rhs.jl")

@testset "Float64 pairs use the fast path only for scalar packed vectors outside audits" begin
    v = [P.pack(0.,0.)]
    a = [1.]
    @test PairedRhs.eligible(Val(false),v,a,a) == !A.AUDIT
end

@testset "Finiteness, signed zero, nonzero counts and fallback" begin
    rng = Xoshiro(240)
    for (x,expected) in ((0.,(true,false)),(-0.,(false,false)),(floatmax(),(true,true)),
                         (nextfloat(0.),(true,true)),(prevfloat(0.),(true,true)),
                         (NaN,(false,true)),(Inf,(false,true)),(-Inf,(false,true)))
        @test PairedRhs.seed(x) === expected
    end
    for x in reinterpret(Float64,rand(rng,UInt64,20000))
        @test PairedRhs.seed(x) === (A.seed_safe(x),!iszero(x))
    end
    v = [P.pack(0.,0.)]
    a = [1.]
    @test !PairedRhs.eligible(Val(true),v,a,a)
    @test !PairedRhs.eligible(Val(false),view(v,:),a,a)
    @test !PairedRhs.eligible(Val(false),v,view(a,:),a)
    @test !PairedRhs.eligible(Val(false),v,a,Float32[1])
end

function verify_pair!(data,base,a,b)
    gx,gy,nx,ny = PairedRhs.prepare!(data,base,a,b)
    x = a[base.row_order]
    y = b[base.row_order]
    s = base.scaling[base.row_order]
    if base.divide_scaling
        x ./= s
        y ./= s
    else
        x .*= s
        y .*= s
    end
    @test reinterpret(UInt64,data) == reinterpret(UInt64,P.pack.(x,y))
    @test (gx,gy,nx,ny) === (all(A.seed_safe,x),all(A.seed_safe,y),count(!iszero,x),count(!iszero,y))
    @test (@allocated PairedRhs.prepare!(data,base,a,b)) == 0
end

@testset "Permutation, scaling, sparse and dense inputs" begin
    rng = Xoshiro(240)
    for n in (0,1,16,343462), divide in (true,false)
        v = Vector{P.Lane}(undef,n)
        a,b = randn(rng,n),randn(rng,n)
        base = (;row_order=randperm(rng,n),scaling=rand(rng,[1.,2.,-3.,0.5],n),divide_scaling=divide)
        verify_pair!(v,base,a,b)
        fill!(a,0.)
        fill!(b,0.)
        if n>0
            a[1] = -0.
            b[end] = nextfloat(0.)
            @test_throws BoundsError PairedRhs.prepare!(v,base,a,Float64[])
        end
        verify_pair!(v,base,a,b)
        if n>=16
            a[1:6] = [NaN,Inf,-Inf,floatmax(),-floatmin(),-0.]
            b[1:5] = [1.,2.,NaN,Inf,-Inf]
            verify_pair!(v,base,a,b)
        end
    end
end
