include(joinpath(pwd(),"diagnostics/ft-paired-permutation-integrated/reproduce/fixtures.jl"))
module Study
include("kernel.jl")
end

function test_perm(s,from,to,pos)
    n=length(s)
    ref=fill(P.pack(-0.,1.),n); zref=zeros(n)
    data=similar(ref); z=similar(zref)
    flags=PairedPermutation.permute!(ref,s,from,to,pos,zref)
    for arm in 3:length(Study.ARMS)
        fill!(data,P.pack(-0.,1.)); fill!(z,NaN)
        got=Study.permute!(arm,data,s,from,to,pos,z)
        @test got===flags
        @test bits_equal(ref,data)
        @test bits_equal(zref,z)
        @test (@allocated Study.permute!(arm,data,s,from,to,pos,z))==0
    end
end
@testset "Every indirect index and inverse, signed spike, exact counts and flags" begin
    rng=Xoshiro(240)
    specials=[0.,-0.,prevfloat(0.),nextfloat(0.),-floatmax(),floatmax(),Inf,-Inf,NaN]
    for n in (0,1,7,8,9,16,19,32,63,64,71,257,343462)
        ident=collect(1:n)
        perm=randperm(rng,n)
        shifted=circshift(ident,5)
        for (f,t) in ((ident,ident),(shifted,shifted),(perm,perm),(perm,shifted))
            pos=invperm(t)
            test_perm(fill(P.pack(0.,-0.),n),f,t,pos)
            test_perm(fill(P.pack(-0.,0.),n),f,t,pos)
            test_perm([P.pack(randn(rng),randn(rng)) for _ in 1:n],f,t,pos)
            test_perm([P.pack(rand(rng,specials),rand(rng,specials)) for _ in 1:n],f,t,pos)
            test_perm([P.pack(reinterpret(Float64,rand(rng,UInt64)),reinterpret(Float64,rand(rng,UInt64))) for _ in 1:n],f,t,pos)
        end
        n<2 && continue
        s=[P.pack(Float64(i),-0.) for i in 1:n]
        for k in (n<=71 ? (1:n) : (1,8,17,n))
            bad=copy(ident); bad[k]=k%n+1
            test_perm(s,bad,ident,ident)
            test_perm(s,ident,bad,ident)
            test_perm(s,ident,ident,bad)
        end
        n>32 && continue
        d=similar(s);z=zeros(n)
        for arm in 3:length(Study.ARMS), k in 1:n, j in (0,-1,n+1,typemax(Int),typemin(Int))
            bad=copy(ident);bad[k]=j
            @test_throws BoundsError Study.permute!(arm,d,s,bad,ident,ident,z)
            @test_throws BoundsError Study.permute!(arm,d,s,ident,bad,ident,z)
        end
    end
end
