using Test, SparseArrays, Random
module JS end
const HIST = joinpath(pwd(),"diagnostics/ft-ftran-history-integrated/reproduce")
include(joinpath(HIST,"stages.jl"))
const source = get(ENV,"FT_L_PROOF_VERSION","arrays") == "arrays" ? "adaptive.jl" : "adaptive-reference.jl"
Core.eval(Main,only(x for x in Meta.parseall(read(joinpath(HIST,source),String)).args
    if Meta.isexpr(x,:module) && x.args[2] == :AdaptiveFtran))
include(joinpath(HIST,"paired.jl"))
const P = PackedPair
const A = AdaptiveFtran
mutable struct Factor
    base::NamedTuple
    work::Vector{Float64}
end
factor(L) = Factor((;lower=L),zeros(size(L,1)))
fixture(n,js) = sparse([collect(1:n); js .+ 1], [collect(1:n); js],
                      [ones(n); fill(-0.5,length(js))],n,n)

# Without this integration the original loop visits every column.
include("lower.jl")
@testset "Only the columns with work are retained after a verified solve" begin
    L = fixture(129,[1,64,65,128])
    f = factor(L)
    @test A.lower_ok(f)
    data = fill(P.pack(1.,-2.),129)
    PairedLower.solve!(Val(false),data,L,true,true,true,f)
    @test data[66] == P.pack(1.75,-3.5)
    active = PairedLower.index().cols
    @test active == (A.AUDIT || source != "adaptive.jl" ? Int[] : [1,64,65,128])
end

function check!(f,initial,sx,sy,ok; data=copy(initial))
    L = f.base.lower
    ref = copy(initial)
    P.lower!(Val(false),ref,L,sx,sy)
    PairedLower.solve!(Val(false),data,L,sx,sy,ok,f)
    @test reinterpret(UInt64,ref) == reinterpret(UInt64,data)
end

@testset "Original order, clipped blocks, dense fallback and signed zeros" begin
    rng = Xoshiro(240)
    idx = PairedLower.index()
    for n in (0,1,16,63,64,65,127,129,257,513,1024),
        js in (Int[],collect(1:n-1),collect(1:16:n-1),collect(1:min(n÷8+1,n-1)))
        L = fixture(n,js)
        isempty(js) || (L.nzval[2] = -0.0)
        f = factor(L)
        prev = idx.proof
        @test A.lower_ok(f)
        for sx in (false,true), sy in (false,true)
            check!(f,[P.pack(i%3==0 ? -0.0 : -i/3, isodd(i) ? nextfloat(0.) : 0.0) for i in 1:n],sx,sy,true)
            check!(f,[P.pack(randn(rng),randn(rng)) for i in 1:n],sx,sy,true)
        end
        if A.AUDIT || !PairedLower.SUPPORTED || length(js)>n÷8
            @test idx.proof === prev
        else
            @test idx.proof === A.PROOFS[f]
            @test idx.cols == js
        end
    end
end

if PairedLower.SUPPORTED && !A.AUDIT
@testset "Independent buffers, changed factors, invalidated and rejected proofs" begin
    idx = PairedLower.index()
    f = factor(fixture(513,[3,512]))
    initial = fill(P.pack(-1.,1.),513)
    @test fetch(@async PairedLower.index()) !== idx
    for j in (2,2,63,257)
        f.base=(;lower=fixture(513,[j,512]))
        prev = idx.proof
        check!(f,initial,true,false,true)
        @test idx.proof === prev
        @test A.lower_ok(f)
        check!(f,initial,true,false,false)
        check!(f,initial,true,false,true;data=view(copy(initial),:))
        @test idx.proof === prev
        check!(f,initial,true,false,true)
        @test idx.cols == [j,512]
        @test idx.proof === A.PROOFS[f] !== prev
        A.invalidate!(f)
        prev = idx.proof
        check!(f,initial,true,false,true)
        @test idx.proof === prev
        @test A.lower_ok(f)
        check!(f,initial,true,false,true)
        @test idx.proof === A.PROOFS[f] !== prev
    end
    for (slot,value) in ((1,-1.),(2,Inf))
        L = fixture(513,[1,256])
        L.nzval[slot] = value
        f.base=(;lower=L)
        @test !A.lower_ok(f)
        prev = idx.proof
        check!(f,initial,false,false,false)
        check!(f,initial,false,false,true)
        @test idx.proof === prev
    end
end
end
