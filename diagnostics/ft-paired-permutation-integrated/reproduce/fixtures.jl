include(joinpath(pwd(),"diagnostics/ft-paired-rhs-post-guard-integrated/reproduce/fixtures.jl"))
include("loader.jl")
include("permutation.jl")

# Compile the actual permutation fragment and the original spike saver.
function expressions(file)
    Meta.parseall(read(file,String)).args
end
const SNAP = joinpath(HIST,"../snapshot/src")
Core.eval(JS,only(x for x in expressions(joinpath(SNAP,"triangular_factorization.jl"))
    if Meta.isexpr(x,:struct) && Meta.isexpr(x.args[2],:curly) && x.args[2].args[1]===:PreparedTriangularSpike))
for x in expressions(joinpath(SNAP,"triangular_spikes.jl"))
    if (Meta.isexpr(x,:function) || Meta.isexpr(x,:(=))) &&
            Meta.isexpr(x.args[1],:call) && x.args[1].args[1]===:_save_prepared_spike! && length(x.args[1].args)==4
        Core.eval(JS,x)
    end
end
function compile_fragment(name,patched)
    pair=only(x for x in expressions(joinpath(HIST,"paired.jl")) if Meta.isexpr(x,:module) && x.args[2]==:PackedPair)
    k=only(x for x in pair.args[end].args if Meta.isexpr(x,:function) && x.args[1]==:(kernel!(mode,out,s,f,a,b,scratch)))
    patched && PermutationIntegration.patch(k)
    branch=only(x for x in k.args[end].args if Meta.isexpr(x,:if) && x.args[1]==:(isnothing(order)))
    block=branch.args[end].args
    stop=only(findall(==(:(columns=JS._dense_upper_columns(f))),block))
    Core.eval(P,:(function $name(mode,upper_data,lower_data,cache,order,entry)
        n=length(lower_data)
        fused_save=false
        $(block[1:stop-1]...)
        (gx,gy,nx,ny,fused_save)
    end))
end
compile_fragment(:original_permutation!,false)
compile_fragment(:integrated_permutation!,true)
const FAST=Sys.ARCH===:aarch64 && !A.AUDIT
entry_for(n)=JS.PreparedTriangularSpike{Float64}(nothing,zeros(n),fill(NaN,n))
bits_equal(a,b)=reinterpret(UInt64,a)==reinterpret(UInt64,b)

@testset "Spike reads the last write on repeated destinations" begin
    s=[P.pack(1.,-0.),P.pack(2.,0.),P.pack(3.,4.)]
    d=similar(s); cache=(;order=[2,3,1]); e=entry_for(3)
    good=(;order=[3,1,2],positions=[2,3,1])
    run=P.integrated_permutation!
    @test run(Val(false),d,s,cache,good,e)===(true,false,3,1,FAST)
    @test e.spike==[2.,3.,1.]
    @test !run(Val(false),d,s,cache,merge(good,(;order=[3,3,2])),e)[5]
    @test e.spike==[3.,3.,1.]
    @test !run(Val(false),d,s,cache,merge(good,(;positions=[2,3])),e)[5]
    @test e.spike==[2.,3.,1.]
    @test !run(Val(false),d,s,cache,merge(good,(;positions=[2,3,3])),e)[5]
    @test !run(Val(true),d,s,cache,good,e)[5]
    @test !run(Val(false),d,s,cache,good,nothing)[5]
    @test !run(Val(false),copy(s),s,(;order=view(cache.order,:)),good,e)[5]
    @test !run(Val(false),d,d,cache,good,e)[5]
    e.destination=zeros(3)
    @test !run(Val(false),d,s,cache,good,e)[5]
    e.destination=nothing
    resize!(e.spike,0)
    @test !run(Val(false),d,s,cache,good,e)[5]
    @test e.spike==[2.,3.,1.]
    for j in (0,-1,4,typemax(Int),typemin(Int))
        @test_throws BoundsError run(Val(false),d,s,(;order=[1,j,3]),good,e)
        @test_throws BoundsError run(Val(false),d,s,cache,merge(good,(;order=[1,2,j])),e)
    end
end

function check_pair(s,from,to)
    n=length(s)
    cache=(;order=from); order=(;order=to,positions=invperm(to))
    expected=similar(s); data=similar(s)
    ref=entry_for(n); e=entry_for(n)
    flags=P.original_permutation!(Val(false),expected,s,cache,order,ref)
    got=P.integrated_permutation!(Val(false),data,s,cache,order,e)
    @test got[1:4]===flags[1:4]
    @test got[5]==FAST
    @test bits_equal(expected,data)
    @test bits_equal(ref.spike,e.spike)
    @test (@allocated P.integrated_permutation!(Val(false),data,s,cache,order,e))==0
end
@testset "Permutation reproduces both lanes, flags, counts and spike bits" begin
    rng=Xoshiro(240)
    specials=[0.,-0.,prevfloat(0.),nextfloat(0.),-floatmax(),floatmax(),Inf,-Inf,NaN]
    for n in (0,1,7,9,257,343462)
        from=randperm(rng,n); to=randperm(rng,n)
        check_pair(fill(P.pack(0.,-0.),n),from,to)
        check_pair(fill(P.pack(-0.,0.),n),from,to)
        check_pair([P.pack(randn(rng),randn(rng)) for _ in 1:n],from,to)
        check_pair([P.pack(rand(rng,specials),rand(rng,specials)) for _ in 1:n],from,to)
        check_pair([P.pack(reinterpret(Float64,rand(rng,UInt64)),reinterpret(Float64,rand(rng,UInt64))) for _ in 1:n],from,to)
    end
end
