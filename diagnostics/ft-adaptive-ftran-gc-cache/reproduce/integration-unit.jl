include("load.jl")
include("select-proof.jl")
using Test,Random
const AF=AdaptiveFtran
const ST=AdaptiveStages
function main()
 rng=MersenneTwister(143);n=32;B=Matrix{Float64}(I,n,n)
 for i in 1:n-1;B[i+1,i]=.25;B[i,i+1]=-.125;end
 f=ChainFT.Factor(B)
 @test AF.lower_ok(f)
 original_lower=f.base.lower
 @test AF.proof_matches(AF.PROOFS[f],original_lower,length(f.work))
 # Wrapper eligibility must inspect scaled values and preserve signs.
 values=[0.,-0.,nextfloat(0.),-nextfloat(0.),1.,-2.,Inf,-Inf,NaN]
 for v in values
  rhs=zeros(n);rhs[end]=v
  x=similar(rhs);y=similar(rhs)
  JS._backend_forward_solve!(x,f.base,rhs);AF.lower_forward!(y,f,rhs)
  @test isequal(x,y)
 end
 for k in 1:24
  a=zeros(n);b=zeros(n);a[rand(rng,1:n,2)].=randn(rng,2)
  if iseven(k);b.=randn(rng,n);else;b[rand(rng,1:n,3)].=randn(rng,3);end
  k==3&&(a[2]=-0.);k==4&&(b[3]=-0.);k==5&&(a[end]=nextfloat(0.));k==6&&(b[end]=floatmax(Float64))
  fa=JS.copy_basis_factorization(f);fb=JS.copy_basis_factorization(f)
  sa=PairFT.State(n);sb=PairFT.State(n);x=zeros(n);y=zeros(n)
  PairFT._af_saved_kernel!(x,sa,fa,a,b);PairFT.kernel!(y,sb,fb,a,b)
  @test isequal(x,y)&&isequal(sa.tau,sb.tau)
  @test isequal(fa.work,fb.work)&&isequal(sa.work,sb.work)
  pa=fa.row_cache.prepared;pb=fb.row_cache.prepared
  @test pa.next==pb.next
  for (u,v) in zip(pa.entries,pb.entries)
   @test isnothing(u.destination)==isnothing(v.destination)
  end
  # begin_prepared resizes BOTH slots without initializing the unused slot.
  # Compare the actually written slot; unused bytes have no value contract.
  u=pa.entries[3-pa.next];v=pb.entries[3-pb.next]
  @test isequal(u.spike,v.spike)&&isequal(u.direction,v.direction)
  # Ordinary (nonpaired) public FTRAN is compared with direct lower + exact
  # original finish, without invoking the adaptive forward wrapper.
  fa=JS.copy_basis_factorization(f);fb=JS.copy_basis_factorization(f)
  JS._backend_forward_solve!(x,fa.base,a);JS._af_saved_finish!(x,fa,nothing,n)
  JS.forward_solve!(y,fb,a)
  @test isequal(x,y)&&isequal(fa.work,fb.work)
 end
 # Copy / actual basis replacement invalidates proof by weak backing-array identities.
 c=JS.copy_basis_factorization(f);@test AF.lower_ok(c)
 @test AF.PROOFS[c]!==AF.PROOFS[f]
 JS.refactorize!(f,2B);@test AF.lower_ok(f)
 @test AF.proof_matches(AF.PROOFS[f],f.base.lower,length(f.work))
 @test f.base.lower!==original_lower
 # Float32 remains the exact existing manager path.
 f32=ChainFT.Factor(Matrix{Float32}(I,8,8));a32=Float32[1,0,0,-0.,0,0,0,0];x=similar(a32)
 JS.forward_solve!(x,f32,a32);@test isequal(x,a32)
 # Deliberately modified read-only L requires explicit invalidation in tests.
 L=f.base.lower;slot=findfirst(i->i>1,L.rowval)
 if !isnothing(slot)
  old=L.nzval[slot];L.nzval[slot]=Inf;AF.invalidate!(f)
  @test !AF.lower_ok(f);L.nzval[slot]=old;AF.invalidate!(f);@test AF.lower_ok(f)
 end
 @test get(AF.COUNTS,"lower_exact_rhs",0)>0
 @test get(AF.COUNTS,"upper_exact_rhs",0)>0
end
passed=false
try
 @testset "adaptive FTRAN integration" begin main() end
 global passed=true
finally
 persist(ARGS[1],Dict("passed"=>passed,"adaptive"=>AF.report(),"no_LP_solve"=>true))
end
