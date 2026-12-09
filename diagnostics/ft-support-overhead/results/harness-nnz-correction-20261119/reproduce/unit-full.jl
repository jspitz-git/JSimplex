if !isdefined(Main,:SparseRoute)
 include("load-current.jl");include("route.jl");include("test-helpers.jl")
end
function main()
 tests=@testset "Sparse support routing contracts" begin
  @testset "Sparse U/L, signs, scale/permutation and original residual" begin
   for lower in (false,true),permuted in (false,true),row in (1,2,9,96,128),alias in (:none,:spike,:rhs)
    f=synthetic(;lower,permuted);B=original_matrix(f);unit=zeros(128);unit[row]=1.
    x,rf,cf,rc,c=compare_unit(f,row;alias)
    @test norm(transpose(B)*x-unit,Inf)<=1e-12
    q=JS.solve_quality!(JS.SolveQualityScratch(Float64,128),B,x,unit,ChainFT.POLICY64;transposed=true)
    @test q.finite&&q.reliable
    if lower&&row==1&&!permuted;@test get(c,"lower_sparse",0)==1;end
   end
  end
  @testset "Explicit stored zeros and signed zeros" begin
   f=synthetic(;lower=true)
   f.base.lower.nzval[2]=-0.;f.upper[2].values[1]=-0.
   compare_unit(f,1);compare_unit(f,2)
  end
  @testset "Dense graph limits and short suffix" begin
   _,_,_,_,c=compare_unit(synthetic(;dense_upper=true),1);@test get(c,"upper_dense_fallback",0)==1
   _,_,_,_,c=compare_unit(synthetic(;lower=true,dense_lower=true),64);@test get(c,"lower_dense_fallback",0)==1
   _,_,g,_,c=compare_unit(synthetic(),128);@test get(c,"upper_short_suffix",0)==1;@test !haskey(SparseRoute.STATES,g)
  end
  @testset "Nonfinite replay and dirty upper" begin
   f=synthetic();f.upper[1].values[end]=nextfloat(0.)
   _,_,_,_,c=compare_unit(f,1);@test get(c,"upper_nonfinite_replay",0)==1
   f=synthetic(;lower=true);f.base.lower.nzval[2]=floatmax(Float64);f.base.lower.nzval[4]=floatmax(Float64)
   _,_,_,_,c=compare_unit(f,3);@test get(c,"lower_nonfinite_replay",0)==1
   f=synthetic();push!(f.updates,JS.ForrestTomlinUpdate{Float64}(1,[2],[Inf],Int[]))
   _,_,_,_,c=compare_unit(f,9);@test get(c,"history_nonfinite_replay",0)==1
   f=synthetic();f.row_cache.upper_prefix_safe=false
   _,_,_,_,c=compare_unit(f,1;dirty=true);@test get(c,"upper_environment_fallback",0)==1
  end
  @testset "History, swaps, alias and ordinary RHS" begin
   f=synthetic(;lower=true)
   for (p,idx,mu,swaps) in ((3,[4,7],[.25,-.5],[4]),(8,[9,12],[-.25,.5],Int[]))
    push!(f.updates,JS.ForrestTomlinUpdate{Float64}(p,idx,mu,swaps))
   end
   for row in (1,5,16,64),alias in (:none,:spike,:rhs);compare_unit(f,row;alias);end
   g=JS.copy_basis_factorization(f);rhs=collect(1.:128.);x=zeros(128);y=similar(x)
   SparseRoute.ENABLED[]=false;JS.transpose_solve!(x,f,rhs)
   SparseRoute.ENABLED[]=true;JS.transpose_solve!(y,g,rhs);@test isequal(x,y)
   @test !haskey(SparseRoute.STATES,g)||!SparseRoute.STATES[g].active
   for arm in (false,true)
    SparseRoute.ENABLED[]=arm;unit=zeros(128);unit[1]=1.
    @test_throws ArgumentError JS.transpose_solve!(f.work,f,JS._unit_transpose_rhs(f,unit,1))
   end
   SparseRoute.ENABLED[]=true
  end
  @testset "Floating-point environment" begin
   old=get_zero_subnormals()
   try
    set_zero_subnormals(true)
    _,_,_,_,c=compare_unit(synthetic(),1);@test get(c,"upper_environment_fallback",0)==1
   finally;set_zero_subnormals(old);end
   old=Base.Rounding.rounding_raw(Float64)
   try
    Base.Rounding.setrounding_raw(Float64,Base.Rounding.to_fenv(RoundDown))
    _,_,_,_,c=compare_unit(synthetic(),1);@test get(c,"upper_environment_fallback",0)==1
   finally;Base.Rounding.setrounding_raw(Float64,old);end
  end
  @testset "Copy, refactorization and weak ownership" begin
   _,f,g,_,_=compare_unit(synthetic(;lower=true),1)
   c=SparseRoute.STATES[g];@test c.lower===g.base.lower
   h=JS.copy_basis_factorization(g);@test !haskey(SparseRoute.STATES,h)
   ch=SparseRoute.context(h);@test ch!==c&&ch.upper!==c.upper&&ch.uq!==c.uq
   @test h.base.lower===g.base.lower # existing immutable numerical storage contract
   oldbase=g.base;JS.refactorize!(g,Matrix{Float64}(I,128,128))
   @test g.base!==oldbase&&c.lower===nothing&&isempty(c.cols)&&!c.active
   oldbase=g.base;before=numeric_digest(g)
   @test_throws Exception JS.refactorize!(g,zeros(128,128))
   @test g.base===oldbase&&before==numeric_digest(g)
   JS.refactorize!(g,Matrix{Float64}(I,64,64));@test !haskey(SparseRoute.STATES,g)
   weak=weakfactor();GC.gc();GC.gc();@test weak.value===nothing
  end
  @testset "Float32 retains native path" begin
   B=Matrix{Float32}(I,16,16);B[1,2]=.25f0
   f=ChainFT.Factor(B);g=ChainFT.Factor(B);unit=zeros(Float32,16);unit[1]=1;x=similar(unit);y=similar(unit)
   SparseRoute.ENABLED[]=false;JS.transpose_solve!(x,f,JS._unit_transpose_rhs(f,unit,1))
   SparseRoute.ENABLED[]=true;JS.transpose_solve!(y,g,JS._unit_transpose_rhs(g,unit,1))
   @test isequal(x,y)&&!haskey(SparseRoute.STATES,g)
  end
 end
 persist(joinpath(OUT,"unit-full.toml"),Dict("passed"=>true,"assertions"=>Test.get_test_counts(tests).passes+Test.get_test_counts(tests).cumulative_passes,"work_instrumented"=>SparseRoute.WORK))
end
Base.invokelatest(main)
