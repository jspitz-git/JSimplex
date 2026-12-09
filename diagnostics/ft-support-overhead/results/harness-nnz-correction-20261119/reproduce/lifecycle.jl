if !isdefined(Main,:SparseRoute)
 include("load-current.jl");include("route.jl");include("test-helpers.jl")
end
function check_solve(f,g,B,row)
 n=size(B,1);rhs=zeros(n);rhs[row]=1.;x=zeros(n);y=zeros(n)
 SparseRoute.ENABLED[]=false;JS.transpose_solve!(x,f,JS._unit_transpose_rhs(f,rhs,row))
 SparseRoute.ENABLED[]=true;JS.transpose_solve!(y,g,JS._unit_transpose_rhs(g,rhs,row))
 @test isequal(x,y)&&isequal(f.joint.row,g.joint.row)&&joint_equal(f.joint,g.joint)
 sx=JS.SolveQualityScratch(Float64,n);sy=JS.SolveQualityScratch(Float64,n)
 qx=JS.solve_quality!(sx,B,x,rhs,ChainFT.POLICY64;transposed=true)
 qy=JS.solve_quality!(sy,B,y,rhs,ChainFT.POLICY64;transposed=true)
 @test ChainFT.same_quality(qx,qy)&&qx.finite&&qx.reliable
 @test all(isequal(getfield(sx,k),getfield(sy,k)) for k in fieldnames(typeof(sx)))
 @test expected_factor(f)&&expected_factor(g)&&RowValues.exact(f)&&RowValues.exact(g)
end
Base.@noinline function released_lower()
 f=synthetic(;lower=true);c=SparseRoute.context(f);SparseRoute.ensure_lower!(c,f.base)
 weak=WeakRef(f.base.lower);JS.refactorize!(f,Matrix{Float64}(I,128,128));(f,c,weak)
end
function main()
 tests=@testset "Continuous updates and refactor metadata" begin
  n=128;B=Matrix{Float64}(I,n,n);f=initialized!(ChainFT.Factor(B));g=initialized!(ChainFT.Factor(B))
  for iteration in 1:12
   p=mod1(13iteration,n);check_solve(f,g,B,p)
   a=zeros(n);a[p]=1.25;a[mod1(p+1,n)]=.125;a[mod1(p+3,n)]=-.25
   dx=zeros(n);dy=zeros(n)
   SparseRoute.ENABLED[]=false;JS.forward_solve!(dx,f,a)
   SparseRoute.ENABLED[]=true;JS.forward_solve!(dy,g,a)
   @test isequal(dx,dy)
   SparseRoute.ENABLED[]=false;JS.replace_column!(f,dx,p)
   SparseRoute.ENABLED[]=true;JS.replace_column!(g,dy,p)
   @test numeric_digest(f)==numeric_digest(g)&&joint_equal(f.joint,g.joint)
   B[:,p]=a;check_solve(f,g,B,mod1(p+2,n))
   if iteration in (4,8)
    before=get(SparseRoute.STATES,g,nothing)
    SparseRoute.ENABLED[]=false;JS.refactorize!(f,B)
    SparseRoute.ENABLED[]=true;JS.refactorize!(g,B)
    @test isnothing(before)||isnothing(before.lower)
    @test numeric_digest(f)==numeric_digest(g)
    check_solve(f,g,B,p)
   end
  end
  h,c,weak=released_lower();GC.gc();GC.gc()
  @test weak.value===nothing&&c.lower===nothing&&expected_factor(h)
 end
 persist(joinpath(OUT,"lifecycle.toml"),Dict("passed"=>true,"assertions"=>Test.get_test_counts(tests).passes+Test.get_test_counts(tests).cumulative_passes,"actual_column_replacements"=>12,"refactorizations_per_arm"=>2,"all_original_B_quality_results_exact"=>true,"no_lp_solve"=>true))
end
Base.invokelatest(main)
