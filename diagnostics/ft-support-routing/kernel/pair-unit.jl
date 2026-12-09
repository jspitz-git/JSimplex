const ARM="prototype"
include("load.jl");install!()
include("fused-build.jl");FusedBuild.install!()
using Test,Random
include("pair.jl");include("light.jl");include("spike.jl");install_spike!();include("btran-exact.jl");BtranReuse.install!()
include("reuse-slim.jl");ReuseSlim.install!()
Random.seed!(71023)
@testset "paired FTRAN numerical result and structural work" begin
 for n in (0,1,9,31)
  A=spdiagm(0=>fill(4.0,n));n>1&&(A+=sprandn(n,n,0.25))
  f=ChainFT.Factor(A)
  a=randn(n);b=randn(n);x=zeros(n);y=zeros(n)
  xr=zeros(n);yr=zeros(n)
  PairFT.raw_single!(xr,f,a);PairFT.raw_single!(yr,f,b)
  state=PairFT.State(n)
  PairFT.kernel!(x,state,f,a,b)
  @test isequal(x,xr)
  @test isequal(state.tau,yr)
  @test PairFT.SHARED_ENTRY_ESTIMATE[]>0 || n==0
  if n>0
   @test JS._copy_prepared_spike!(f,x)
   x[1]=nextfloat(x[1]);@test !JS._copy_prepared_spike!(f,x)
  end
 end
end
@testset "paired histories, swaps, refactorization and prepared cache schedule" begin
 n=9;B=Matrix{Float64}(I,n,n);f=ChainFT.Factor(B);g=ChainFT.Factor(B)
 s=PairFT.State(n);swaps=0
 for step in 1:75
  row=mod(step-1,n)+1;a=zeros(n);a[row]=2.0;a[mod(row,n)+1]=isodd(step) ? .25 : -.5
  step==1&&(a.=collect(1:n))
  rho=randn(n);x=zeros(n);xr=zeros(n);yr=zeros(n)
  JS.forward_solve!(xr,g,a)
  PairFT.kernel!(x,s,f,a,rho)
  @test isequal(x,xr)
  # Auxiliary DSE solve occurs only now, after guarded pivot selection.
  JS._ordinary_forward_solve!(yr,g,rho)
  JS._invalidate_prepared_destination!(f,yr);JS._invalidate_prepared_destination!(f,yr)
  JS._begin_prepared_spike!(f,yr);copyto!(yr,s.tau)
  ref=zeros(n);PairFT.raw_single!(ref,g,rho);@test isequal(ref,yr)
  @test f.row_cache.prepared.next==g.row_cache.prepared.next
  @test JS._copy_prepared_spike!(f,x)==JS._copy_prepared_spike!(g,xr)
  JS.replace_column!(f,x,row;zero_tolerance=1e-12)
  JS.replace_column!(g,xr,row;zero_tolerance=1e-12)
  @test isequal([(collect(c.indices),c.values) for c in f.upper],[(collect(c.indices),c.values) for c in g.upper])
  @test isequal(f.updates,g.updates) || digest(f.updates)==digest(g.updates)
  @test RowValues.exact(f)
  swaps+=length(last(f.updates).swapped_rows);B[:,row]=a
  if step%9==0
   JS.refactorize!(f,B);JS.refactorize!(g,B)
   @test isempty(f.updates)&&RowValues.exact(f)
  end
 end
 @test swaps>0
 @test_throws ArgumentError PairFT.kernel!(s.tau,s,f,ones(n),ones(n))
 @test_throws DimensionMismatch PairFT.kernel!(zeros(n),s,f,ones(n+1),ones(n))
 @test_throws ArgumentError PairFT.kernel!(f.work,s,f,ones(n),ones(n))
 c=JS.copy_basis_factorization(f);before=digest((c.upper,c.row_columns,c.values_cache))
 PairFT.kernel!(zeros(n),s,f,ones(n),zeros(n))
 @test before==digest((c.upper,c.row_columns,c.values_cache))
end
persist(joinpath(OUT,"pair-unit.toml"),Dict("passed"=>true,"scope"=>"Float64 paired kernel/history/cache; inherited Float32 fallback unchanged","shared_stored_entry_estimate"=>PairFT.SHARED_ENTRY_ESTIMATE[]))
