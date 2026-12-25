include(joinpath(pwd(),"diagnostics/ft-paired-permutation-fixed-integrated/reproduce/fixtures.jl"))
include("loader.jl")
include("reuse8.jl")

# Test the same part of PackedPair.kernel! as the previous fixtures, and
# expose the actual U input instead of assuming it is the second array.
function compile_reuse8()
    pair=only(x for x in expressions(joinpath(HIST,"paired.jl")) if Meta.isexpr(x,:module) && x.args[2]==:PackedPair)
    k=only(x for x in pair.args[end].args if Meta.isexpr(x,:function) && x.args[1]==:(kernel!(mode,out,s,f,a,b,scratch)))
    k=FixedPermutationIntegration.patch(PermutationIntegration.patch(k))
    k=Reuse8Integration.patch(k)
    branch=only(x for x in k.args[end].args if Meta.isexpr(x,:if) && x.args[1]==:(isnothing(order)))
    block=branch.args[end].args
    stop=only(findall(==(:(columns=JS._dense_upper_columns(f))),block))
    Core.eval(P,:(function reuse8_permutation!(mode,upper_data,lower_data,cache,order,entry)
        n=length(lower_data)
        fused_save=false
        $(block[1:stop-1]...)
        (gx,gy,nx,ny,fused_save,upper_data)
    end))
end
compile_reuse8()

function compare_reuse8(src,from,to,pos)
    n=length(src)
    cache=(;order=from)
    order=(;order=to,positions=pos)
    d=fill(P.pack(-0.,1.),n)
    expected=copy(d)
    entry=entry_for(n)
    ref=entry_for(n)
    flags=P.fixed_permutation!(Val(false),expected,src,cache,order,ref)
    s=copy(src)
    got=P.reuse8_permutation!(Val(false),d,s,cache,order,entry)
    reuse=flags[5] && count(i->from[i]!=to[i],eachindex(src))<=1024
    @test got[1:5]===flags
    @test got[6]===(reuse ? s : d)
    @test bits_equal(got[6],expected)
    @test bits_equal(entry.spike,ref.spike)
    @test reuse ? all(v->v===P.pack(-0.,1.),d) : bits_equal(s,src)
    copyto!(s,src)
    @test (@allocated P.reuse8_permutation!(Val(false),d,s,cache,order,entry))==0
end

@testset "Reuse the private L scratch only after validating the whole permutation" begin
    rng=Xoshiro(240)
    specials=(0.,-0.,nextfloat(0.),prevfloat(0.),floatmax(),-floatmax(),Inf,-Inf,NaN)
    for n in (0,1,7,8,9,16,19,64,257,1024,1025,2048,343462)
        ident=collect(1:n)
        shifted=circshift(ident,1)
        perm=randperm(rng,n)
        for (srcmap,dstmap) in ((ident,ident),(ident,shifted),(shifted,shifted),(perm,perm),(perm,shifted))
            inv=invperm(dstmap)
            compare_reuse8(fill(P.pack(0.,-0.),n),srcmap,dstmap,inv)
            compare_reuse8(fill(P.pack(-0.,0.),n),srcmap,dstmap,inv)
            compare_reuse8([P.pack(rand(rng,specials),rand(rng,specials)) for _ in ident],srcmap,dstmap,inv)
            compare_reuse8([P.pack(reinterpret(Float64,rand(rng,UInt64)),reinterpret(Float64,rand(rng,UInt64))) for _ in ident],srcmap,dstmap,inv)
        end
        n<2 && continue
        s=[P.pack(Float64(i),-Float64(i)) for i in ident]
        for k in (n<=64 ? ident : [1,8,17,n])
            bad=copy(ident)
            bad[k]=mod1(k+1,n)
            compare_reuse8(s,bad,ident,ident)
            compare_reuse8(s,ident,bad,ident)
            compare_reuse8(s,ident,ident,bad)
            compare_reuse8(s,shifted,ident,bad)
        end
        n>19 && continue
        for k in ident,j in (0,-1,n+1,typemax(Int),typemin(Int))
            bad=copy(ident); bad[k]=j
            @test_throws BoundsError P.reuse8_permutation!(Val(false),similar(s),s,(;order=bad),(;order=ident,positions=ident),entry_for(n))
            @test_throws BoundsError P.reuse8_permutation!(Val(false),similar(s),s,(;order=ident),(;order=bad,positions=ident),entry_for(n))
        end
    end
end

@testset "Fallback leaves the original source intact and spike reads the last write" begin
    s=[P.pack(1.,-0.),P.pack(2.,0.),P.pack(3.,4.)]
    d=similar(s); cache=(;order=[2,3,1]); e=entry_for(3)
    good=(;order=[3,1,2],positions=[2,3,1])
    run=P.reuse8_permutation!
    @test run(Val(false),d,s,cache,merge(good,(;order=[3,3,2])),e)[6]===d
    @test e.spike==[3.,3.,1.]
    @test run(Val(false),d,s,cache,merge(good,(;positions=[2,3])),e)[6]===d
    @test run(Val(true),d,s,cache,good,e)[6]===d
    @test run(Val(false),d,s,cache,good,nothing)[6]===d
    @test run(Val(false),d,s,(;order=view(cache.order,:)),good,e)[6]===d
    @test !run(Val(false),d,d,cache,good,e)[5]
    resize!(e.spike,0)
    @test run(Val(false),d,s,cache,good,e)[6]===d
    @test e.spike==[2.,3.,1.]
    @test bits_equal(s,[P.pack(1.,-0.),P.pack(2.,0.),P.pack(3.,4.)])
end
