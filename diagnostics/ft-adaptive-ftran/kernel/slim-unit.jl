# Inherited independent native/update/ownership tests, then real overhead regressions.
include("btran-unit.jl")

@testset "same-dimension refactor preserves exclusively owned BTRAN scratch" begin
 for T in (Float32,Float64)
  B=Matrix{T}(I,5,5);f=ChainFT.Factor(B);c=f.joint
  c.mu[1]=one(T);c.rhs[1]=one(T)
  quality=ChainFT.transformation_quality!(c,f,1,T===Float32 ? ChainFT.POLICY32 : ChainFT.POLICY64)
  @test !isnothing(quality)&&quality.reliable&&length(c.quality.compensation)==5
  before_capacity=BtranReuse.memory(f)["joint_capacity_bytes"]
  arrays=(c.row,c.mu,c.rhs,c.indices,c.quality.residual,c.quality.work_residual,c.quality.work_scale,c.quality.terms,c.quality.compensation,c.quality.error_sum)
  JS.refactorize!(f,B)
  @test f.joint===c
  @test all(a===b for (a,b) in zip(arrays,(f.joint.row,f.joint.mu,f.joint.rhs,f.joint.indices,f.joint.quality.residual,f.joint.quality.work_residual,f.joint.quality.work_scale,f.joint.quality.terms,f.joint.quality.compensation,f.joint.quality.error_sum)))
  @test !f.joint.valid&&isempty(f.joint.indices)&&f.joint.slot==0&&f.joint.age==-1
  @test RowValues.exact(f)
  @test BtranReuse.memory(f)["joint_capacity_bytes"]==before_capacity
  copied=JS.copy_basis_factorization(f)
  @test copied.joint!==f.joint&&copied.joint.row!==f.joint.row&&copied.joint.quality.residual!==f.joint.quality.residual
  unit=zeros(T,5);unit[2]=one(T);rho=similar(unit)
  JS.transpose_solve!(rho,f,JS._unit_transpose_rhs(f,unit,2));@test f.joint.valid
  before=digest((f.joint.row,f.joint.mu,f.joint.rhs,f.joint.indices,f.joint.valid,f.joint.slot,f.joint.age));upper=f.upper
  @test_throws Exception JS.refactorize!(f,zeros(T,5,5))
  @test f.joint===c&&f.upper===upper&&before==digest((f.joint.row,f.joint.mu,f.joint.rhs,f.joint.indices,f.joint.valid,f.joint.slot,f.joint.age))
  JS.refactorize!(f,Matrix{T}(I,9,9))
  @test f.joint!==c&&length(f.joint.row)==9&&length(c.row)==5
  @test copied.joint!==f.joint&&length(copied.joint.row)==5&&RowValues.exact(copied)
 end
end
@testset "certificate reads only numerically active rows" begin
 for T in (Float32,Float64)
  n=64;U=Matrix{T}(I,n,n)*T(4);U[1,2]=one(T);U[2,n]=one(T)
  for i in 3:n-1;U[i,n]=one(T);end
  f=fromU(U);column=copy(U[:,1]);column[n]+=T(.25)
  d,k,source,cache=capture_prepare(f,1,column)
  @test ChainFT._exact_original_admission!(f,d,1,k,source)===:accepted
  empty!(BtranReuse.COUNTS);BtranReuse.ACTIVE[]=true
  @test ReuseSlim.row_certificate!(f,d,1,k,source,true)===:accepted
  if BtranReuse.AUDIT
   @test get(BtranReuse.COUNTS,"certificate_coefficient_reads",0)<=4
  end
 end
end
@testset "sparse quality reuses exact owned coefficient rows" begin
 for T in (Float32,Float64)
  n=256;U=Matrix{T}(I,n,n)*T(4);U[1,2]=one(T);U[2,n]=one(T)
  for i in 3:n-1;U[i,n]=one(T);end
  f=fromU(U);column=copy(U[:,1]);column[n]+=T(.25)
  d,k,source,cache=capture_prepare(f,1,column)
  empty!(ChainFT.COUNTS)
  @test ChainFT._exact_original_admission!(f,d,1,k,source)===:accepted
  if ChainFT.AUDIT_WORK
   @test get(ChainFT.COUNTS,:quality_cache_entries,0)==5
   @test get(ChainFT.COUNTS,:quality_oracle_checks,0)==1
  end
 end
end
persist(joinpath(OUT,BtranReuse.AUDIT ? "slim-audit-unit.toml" : "slim-unit.toml"),Dict("passed"=>true,"audit"=>BtranReuse.AUDIT))
const CHECK_FAIL=Ref(false)
@eval ChainFT check!(f,kind)=Main.CHECK_FAIL[]&&kind===:refactor ? error("injected post-build validation failure") : nothing
@testset "post-build failed refactor preserves pending capture and all scratch" begin
 for T in (Float32,Float64)
  B=Matrix{T}(I,4,4);f=ChainFT.Factor(B);e=zeros(T,4);e[3]=one(T)
  JS.transpose_solve!(similar(e),f,JS._unit_transpose_rhs(f,e,3));c=f.joint;upper=f.upper
  before=digest(c);CHECK_FAIL[]=true
  try
   @test_throws ErrorException JS.refactorize!(f,B)
  finally;CHECK_FAIL[]=false;end
  @test f.joint===c&&f.upper===upper&&before==digest(c)&&c.valid
  @test RowValues.exact(f)
 end
end
@testset "row certificate equals saved column certificate with epoch wrap" begin
 rng=MersenneTwister(1739);accepted=0
 for T in (Float32,Float64),n in (4,17,64),density in (.05,.65),k in (1,max(1,n÷2),n)
  U=Matrix{T}(I,n,n)*T(4)
  for j in 2:n,i in 1:j-1;if rand(rng)<density;U[i,j]=rand(rng,T[-.5,-.25,.125,.5]);end;end
  q=randperm(rng,n);f=fromU(U,q);p=q[k];column=copy(U[:,k]);column[n]+=T(.125)
  d,slot,source,cache=capture_prepare(f,p,column)
  reason=ChainFT._exact_original_admission!(f,d,p,slot,source)
  if reason!==:accepted;continue;end
  accepted+=1;g=clone_factor(f);f.epoch=typemax(Int);fill!(f.marks,19)
  old=BtranReuse._slim_saved_certificate!(g,d,p,slot,source,true)
  fresh=ReuseSlim.row_certificate!(f,d,p,slot,source,true)
  @test fresh===old
  if fresh===:accepted
   @test all(RowValues.samebits(x,y) for (x,y) in zip(f.joint.rhs,g.joint.rhs))
   @test RowValues.samebits(f.joint.beta,g.joint.beta)&&f.joint.certified_touch==g.joint.certified_touch
  end
  @test f.epoch==1&&RowValues.exact(f)
 end
 @test accepted>20
end
@testset "quality stale-header fallback keeps original result and enclosures" begin
 for T in (Float32,Float64)
  f=fromU(Matrix{T}(I,128,128)*T(4));c=f.joint;c.mu[1]=one(T);c.rhs[1]=T(4)
  old=deepcopy(c.quality);f.values_cache.row_ids[1]=0
  expected=JS._compensated_solve_quality!(old,ChainFT.UpperView(f),c.mu,c.rhs,T===Float32 ? ChainFT.POLICY32 : ChainFT.POLICY64,true)
  actual=ChainFT.transformation_quality!(c,f,1,T===Float32 ? ChainFT.POLICY32 : ChainFT.POLICY64)
  @test !f.values_cache.valid
  @test ChainFT.same_quality(expected,actual)
  @test all(isequal(getfield(old,name),getfield(c.quality,name)) for name in fieldnames(typeof(old)))
 end
end
persist(joinpath(OUT,BtranReuse.AUDIT ? "slim-audit-unit.toml" : "slim-unit.toml"),Dict("passed"=>true,"audit"=>BtranReuse.AUDIT,"source_checks"=>ReuseSlim.CHECKS))
