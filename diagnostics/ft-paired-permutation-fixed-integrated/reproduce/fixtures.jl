include(joinpath(pwd(),"diagnostics/ft-paired-permutation-integrated/reproduce/fixtures.jl"))
include("loader.jl")
include("fixed.jl")

# Compile the installed L-to-U fragment with exactly the guards from the worker.
function compile_fixed()
    pair=only(x for x in expressions(joinpath(HIST,"paired.jl")) if Meta.isexpr(x,:module) && x.args[2]==:PackedPair)
    k=only(x for x in pair.args[end].args if Meta.isexpr(x,:function) && x.args[1]==:(kernel!(mode,out,s,f,a,b,scratch)))
    k=FixedPermutationIntegration.patch(PermutationIntegration.patch(k))
    branch=only(x for x in k.args[end].args if Meta.isexpr(x,:if) && x.args[1]==:(isnothing(order)))
    block=branch.args[end].args
    stop=only(findall(==(:(columns=JS._dense_upper_columns(f))),block))
    Core.eval(P,:(function fixed_permutation!(mode,upper_data,lower_data,cache,order,entry)
        n=length(lower_data)
        fused_save=false
        $(block[1:stop-1]...)
        (gx,gy,nx,ny,fused_save)
    end))
end
compile_fixed()

function compare_fixed(s,from,to,pos)
    n=length(s)
    d=fill(P.pack(-0.,1.),n); expected=copy(d)
    entry=entry_for(n); ref=entry_for(n)
    cache=(;order=from); order=(;order=to,positions=pos)
    flags=P.integrated_permutation!(Val(false),expected,s,cache,order,ref)
    got=P.fixed_permutation!(Val(false),d,s,cache,order,entry)
    @test got===flags
    @test bits_equal(expected,d)
    @test bits_equal(ref.spike,entry.spike)
    @test (@allocated P.fixed_permutation!(Val(false),d,s,cache,order,entry))==0
end

@testset "Fixed permutation preserves lane and spike bits, inverse checks and fallback" begin
    rng=Xoshiro(240)
    for n in (0,1,2,7,8,17,257,343462)
        ident=collect(1:n)
        from=randperm(rng,n); to=randperm(rng,n)
        for s in (fill(P.pack(-0.,0.),n),fill(P.pack(0.,-0.),n),
                  [P.pack(randn(rng),randn(rng)) for _ in 1:n],
                  [P.pack(reinterpret(Float64,rand(rng,UInt64)),reinterpret(Float64,rand(rng,UInt64))) for _ in 1:n])
            compare_fixed(s,from,to,invperm(to))
        end
        n<2 && continue
        s=[P.pack(Float64(i),-0.) for i in 1:n]
        for k in (n<=17 ? (1:n) : (1,8,17,n))
            bad=copy(ident); bad[k]=k%n+1
            compare_fixed(s,from,bad,ident)
            compare_fixed(s,from,ident,bad)
        end
        n>17 && continue
        for k in eachindex(s), j in (0,-1,n+1,typemax(Int),typemin(Int))
            bad=copy(ident); bad[k]=j
            @test_throws BoundsError P.fixed_permutation!(Val(false),similar(s),s,(;order=bad),(;order=ident,positions=ident),entry_for(n))
            @test_throws BoundsError P.fixed_permutation!(Val(false),similar(s),s,(;order=ident),(;order=bad,positions=ident),entry_for(n))
        end
    end
    s=[P.pack(-0.,NaN),P.pack(Inf,-Inf),P.pack(nextfloat(0.),-0.)]
    good=(;order=[3,1,2],positions=[2,3,1])
    cache=(;order=[2,3,1]); d=similar(s); e=entry_for(3)
    run=P.fixed_permutation!
    @test run(Val(false),d,s,cache,good,e)===(false,false,2,2,FAST)
    @test bits_equal(e.spike,[Inf,nextfloat(0.),-0.])
    @test !run(Val(true),d,s,cache,good,e)[5]
    @test !run(Val(false),d,s,cache,good,nothing)[5]
    @test !run(Val(false),d,s,cache,merge(good,(;positions=[2,3])),e)[5]
    @test !run(Val(false),d,d,cache,good,e)[5]
    @test !run(Val(false),d,s,(;order=view(cache.order,:)),good,e)[5]
    resize!(e.spike,1)
    @test !run(Val(false),d,s,cache,good,e)[5]
    @test bits_equal(e.spike,[Inf,nextfloat(0.),-0.])
end
