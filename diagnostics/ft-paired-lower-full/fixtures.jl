using Test, SparseArrays, Random
module JS end
const HIST = joinpath(pwd(),"diagnostics/ft-ftran-history-integrated/reproduce")
# Load the prototype's unmodified validator, without installing solver hooks.
include(joinpath(HIST,"stages.jl"))
Core.eval(Main,only(x for x in Meta.parseall(read(joinpath(HIST,"adaptive.jl"),String)).args
    if Meta.isexpr(x,:module) && x.args[2] == :AdaptiveFtran))
include(joinpath(HIST,"paired.jl"))
module E
include("kernel.jl")
end
const P = PackedPair
const A = AdaptiveFtran
mutable struct Factor
    base::NamedTuple
    work::Vector{Float64}
end
factor(L) = Factor((;lower=L),zeros(size(L,1)))

function fixture(n,js)
    r = collect(1:n)
    c = copy(r)
    v = ones(n)
    for j in js
        for i in unique((j+1,n))
            j<i<=n || continue
            push!(r,i)
            push!(c,j)
            push!(v,iseven(j) ? -0.5 : 0.25)
        end
    end
    return sparse(r,c,v,n,n)
end

function check!(f,cache,initial,sx,sy,ok)
    L = f.base.lower
    data = copy(initial)
    P.lower!(Val(false),data,L,sx,sy)
    for i in eachindex(E.ARMS)
        other = copy(initial)
        E.solve!(Val(i),cache,Val(false),other,L,sx,sy,ok,f)
        @test reinterpret(UInt64,data) == reinterpret(UInt64,other)
    end
end

@testset "Empty, dense and clipped blocks, dependencies, explicit zeros" begin
    cache = E.Index()
    for n in (0,1,16,63,64,65,257,513), js in (Int[],collect(1:n),[1,16,17,63,64,65,256,257,512])
        L = fixture(n,js)
        if length(L.nzval)>n
            L.nzval[2] = -0.0
        end
        f = factor(L)
        @test A.lower_ok(f)
        initial = [P.pack(i%3==0 ? -0.0 : -i/3, isodd(i) ? nextfloat(0.) : 0.0) for i in 1:n]
        for sx in (false,true), sy in (false,true)
            check!(f,cache,initial,sx,sy,true)
        end
    end
    rng=Xoshiro(240)
    for n in (127,511,1024), density in (0.0001,0.001,0.08)
        L=fixture(n,Int[])
        for j in 1:n, i in j+1:n
            rand(rng)<density && (L[i,j]=randn(rng))
        end
        f=factor(L)
        @test A.lower_ok(f)
        for sx in (false,true),sy in (false,true)
            check!(f,cache,[P.pack(randn(rng),randn(rng)) for _ in 1:n],sx,sy,true)
        end
    end
end

@testset "Index ownership, refactorization, rejected proof and unchanged original route" begin
    idx = E.Index()
    f = factor(fixture(513,[2,16,512]))
    initial=[P.pack(-1.,1.) for _ in 1:513]
    for j in (2,2,63,257)
        f.base=(;lower=fixture(513,[j,512]))
        @test A.lower_ok(f)
        check!(f,idx,initial,true,false,true)
        @test idx.cols==[j,512]
        @test idx.proof===A.PROOFS[f]
    end
    @test idx.builds==4
    check!(f,idx,initial,true,false,true)
    @test idx.builds==4
    A.invalidate!(f)
    check!(f,idx,initial,true,false,true)
    @test idx.builds==4
    @test A.lower_ok(f)
    check!(f,idx,initial,true,false,true)
    @test idx.builds==5
    L = fixture(513,[1,256])
    L.nzval[1] = -1.
    f.base=(;lower=L)
    @test !A.lower_ok(f)
    check!(f,idx,initial,false,false,false)
    @test idx.builds==5
    L=fixture(513,[3,511])
    L.nzval[2]=Inf
    f.base=(;lower=L)
    @test !A.lower_ok(f)
    check!(f,idx,initial,false,false,false)
    @test idx.builds==5
end
