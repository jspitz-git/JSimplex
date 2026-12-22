include(joinpath(pwd(),"diagnostics/ft-paired-rhs-post-guard-integrated/reproduce/fixtures.jl"))
module Study
include("kernel.jl")
end
function perm_test(lower,from,to,pos)
    n=length(lower)
    expected=fill(P.pack(-0.,1.),n)
    data=copy(expected); spike=zeros(n)
    x=y=true; a=b=0
    for i in 1:n
        v=lower[from[i]]
        expected[to[i]]=v
        x &= A.seed_safe(P.firstlane(v)); y &= A.seed_safe(P.secondlane(v))
        a+=!iszero(P.firstlane(v)); b+=!iszero(P.secondlane(v))
    end
    for arm in 3:6
        copyto!(data,fill(P.pack(-0.,1.),n))
        r=Study.permute!(arm,data,lower,from,to,pos,spike)
        @test r[1:4]===(x,y,a,b)
        @test reinterpret(UInt64,data)==reinterpret(UInt64,expected)
        @test r[5]==(arm>=5 && all(pos[to[i]]==i for i in 1:n))
        if r[5]
            @test reinterpret(UInt64,spike)==reinterpret(UInt64,[P.firstlane(data[j]) for j in to])
        end
        @test (@allocated Study.permute!(arm,data,lower,from,to,pos,spike))==0
    end
end
@testset "Permutation, exact bit masks, verified first lane and fallbacks" begin
    rng=Xoshiro(240)
    specials=[0.,-0.,prevfloat(0.),nextfloat(0.),-floatmax(),floatmax(),Inf,-Inf,NaN]
    for n in (0,1,7,8,9,16,19,257,343462)
        from=randperm(rng,n); to=randperm(rng,n); pos=invperm(to)
        v=fill(P.pack(-0.,0.),n)
        perm_test(v,from,to,pos)
        perm_test(fill(P.pack(0.,-0.),n),from,to,pos)
        perm_test([P.pack(randn(rng),randn(rng)) for _ in 1:n],from,to,pos)
        perm_test([P.pack(rand(rng,specials),rand(rng,specials)) for _ in 1:n],from,to,pos)
        perm_test([P.pack(reinterpret(Float64,rand(rng,UInt64)),reinterpret(Float64,rand(rng,UInt64))) for _ in 1:n],from,to,pos)
        n<2 && continue
        bad=copy(to);bad[1]=bad[2]
        perm_test(v,from,bad,pos)
        perm_test(v,from,to,zeros(Int,n))
        data=similar(v);spike=zeros(n)
        @test Study.eligible(Val(false),data,v,from,to,n)==(Sys.ARCH===:aarch64&&!A.AUDIT)
        @test !Study.eligible(Val(true),data,v,from,to,n)
        @test !Study.eligible(Val(false),v,v,from,to,n)
        @test !Study.eligible(Val(false),data,v,from,to,n+1)
        @test !Study.eligible(Val(false),data,v,from,view(to,:),n)
        @test !Study.can_fuse(nothing,data,v,from,to,pos)
        e=(;spike,destination=nothing)
        @test Study.can_fuse(e,data,v,from,to,pos)
        @test !Study.can_fuse(merge(e,(;destination=spike)),data,v,from,to,pos)
        @test !Study.can_fuse(e,data,v,from,to,pos[2:end])
        for arm in 3:6,k in (1,n),j in (typemin(Int),0,-1,n+1,typemax(Int))
            broken=copy(from);broken[k]=j
            @test_throws BoundsError Study.permute!(arm,data,v,broken,to,pos,spike)
            @test_throws BoundsError Study.permute!(arm,data,v,from,broken,pos,spike)
        end
    end
end
