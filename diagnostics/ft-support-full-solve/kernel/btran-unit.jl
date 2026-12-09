const ARM="prototype"
include("load.jl");include("pair.jl");include("light.jl");include("spike.jl");install_spike!()
include("fused-build.jl");FusedBuild.install!()
if isfile(joinpath(@__DIR__,"btran-exact.jl"));include("btran-exact.jl");BtranReuse.install!();end
if isfile(joinpath(@__DIR__,"reuse-slim.jl"));include("reuse-slim.jl");ReuseSlim.install!();end
using Test,Random
@testset "exact BTRAN mode retains owned coefficient cache and borrowed spike" begin
 for T in (Float32,Float64)
  n=4;f=ChainFT.Factor(Matrix{T}(I,n,n));f.joint=ChainFT.JointCache(T,n,true)
  unit=zeros(T,n);unit[2]=one(T);rho=zeros(T,n)
  JS.transpose_solve!(rho,f,JS._unit_transpose_rhs(f,unit,2))
  @test f.joint.valid
  @test !isnothing(RowValues.acquire(f))
  @test SpikeDirect.supported(f,zeros(T,n),f.values_cache)
 end
end

function fromU(U::Matrix{T},q=collect(1:size(U,1))) where T
 base=ChainFT.native(Matrix{T}(I,size(U,1),size(U,1))).base
 FusedBuild.from_upper(base,sparse(U),q)
end
clone_factor(f)=begin g=deepcopy(f);ChainFT.build_index!(g);g end
function native_step!(f,d,p)
 cache=RowValues.acquire(f);k=JS._prepare_spike!(f,d,p,TOL(eltype(d)))
 ChainFT.direct_cached_native_update!(cache,f,d,p,k,f.spike)
 cache.age=length(f.updates);f
end
TOL(T)=T(1e-12)
function canonical_test(a,b)
 @test a.column_order==b.column_order && a.positions==b.positions
 @test a.row_columns==b.row_columns
 @test all(collect(x.indices)==collect(y.indices)&&length(x.values)==length(y.values)&&all(RowValues.samebits(x.values[i],y.values[i]) for i in eachindex(x.values)) for (x,y) in zip(a.upper,b.upper))
 @test digest(a.updates)==digest(b.updates)
 @test RowValues.exact(a)&&RowValues.exact(b)
 @test all(RowValues.samebits(a.spike[i],b.spike[i]) for i in eachindex(a.spike))
 @test a.row_cache.upper_prefix_safe==b.row_cache.upper_prefix_safe
 @test all(a.seen[i]==(i in a.support) for i in eachindex(a.seen))
end
function capture_prepare(f,p,column)
 T=eltype(column);n=length(column);e=zeros(T,n);e[p]=one(T);rho=zeros(T,n);d=similar(rho)
 JS.transpose_solve!(rho,f,JS._unit_transpose_rhs(f,e,p));JS.forward_solve!(d,f,column)
 cache=RowValues.acquire(f);k,source=SpikeDirect.prepare_for_test(f,d,p,TOL(T),cache)
 d,k,source,cache
end
function compare_step(f,g,p,column)
 T=eltype(column);d,k,source,cache=capture_prepare(f,p,column);e=zeros(T,length(column));JS.forward_solve!(e,g,column)
 @test isequal(d,e)
 source_before=copy(source)
 JS.replace_column!(f,d,p;zero_tolerance=TOL(T));native_step!(g,e,p)
 canonical_test(f,g)
 if source!==f.spike;@test all(RowValues.samebits(source[i],source_before[i]) for i in eachindex(source));end
 f.joint.reason
end
BtranReuse.reset!()
@testset "dyadic exact acceptance and identical native update including indirect support" begin
 for T in (Float32,Float64),n in (2,5,9)
  U=Matrix{T}(I,n,n)*T(4)
  for j in 2:n;U[j-1,j]=one(T);end
  q=reverse(collect(1:n));f=fromU(U,q);g=clone_factor(f);p=q[1]
  column=copy(U[:,1]);column[n]+=T(.25)
  reason=compare_step(f,g,p,column)
  @test reason===:accepted
  rhs=ones(T,n);x=zeros(T,n);y=similar(x)
  JS.forward_solve!(x,f,rhs);JS.forward_solve!(y,g,rhs);@test isequal(x,y)
  JS.transpose_solve!(x,f,rhs);JS.transpose_solve!(y,g,rhs);@test isequal(x,y)
 end
end
@testset "native recurrence rejects one-bit multiplier and row swapping" begin
 for T in (Float32,Float64)
  U=T[4 1 0;0 4 1;0 0 4];f=fromU(U,[3,1,2]);p=3;col=T[4,0,.25]
  d,k,source,cache=capture_prepare(f,p,col)
  @test ChainFT._exact_original_admission!(f,d,p,k,source)===:accepted
  f.joint.mu[2]=nextfloat(f.joint.mu[2])
  @test BtranReuse.certificate!(f,d,p,k,source)===:multiplier_bits
  f.joint.mu[2]=T(-.25);f.joint.mu[3]=nextfloat(T(.0625))
  @test BtranReuse.certificate!(f,d,p,k,source)===:multiplier_bits
  swap=fromU(T[1 2;0 1]);swap.joint.mu[1]=one(T);swap.joint.mu[2]=T(-.5);push!(swap.joint.indices,2)
  @test BtranReuse.certificate!(swap,T[1,1],1,1,T[1,1])===:native_swap
 end
end
@testset "stored signed zero and native incoming pivot contraction" begin
 for T in (Float32,Float64)
  f=fromU(Matrix{T}(I,3,3));g=clone_factor(f)
  # Preserve an explicit negative zero in the authoritative U and rebuild rows.
  ChainFT.original_setvalue!(f,2,1,-zero(T)) # setter drops exact zero, inject raw stored slot next
  insert!(f.upper[2].indices,1,1);insert!(f.upper[2].values,1,-zero(T));ChainFT.build_index!(f);g=clone_factor(f)
  @test compare_step(f,g,1,T[2,.25,0])===:accepted
  f=fromU(T[4 1;0 4]);g=clone_factor(f)
  @test compare_step(f,g,1,T[-0.0,2])===:accepted
  cancel=fromU(T[4 1 0;0 4 1;0 0 4]);cancel_ref=clone_factor(cancel)
  @test compare_step(cancel,cancel_ref,1,T[1,4,16])===:accepted
  h=fromU(T[4 1;0 4]);d,k,source,cache=capture_prepare(h,1,T[2,0])
  @test ChainFT._exact_original_admission!(h,d,1,k,source)===:accepted
  h.joint.mu[2]=T(-.25);h.joint.indices=[2]
  previous_beta=h.joint.beta
  @test BtranReuse.certificate!(h,T[0,1],1,1,T[1,4])===:native_pivot_agreement
  @test RowValues.samebits(h.joint.beta,previous_beta)
 end
end
@testset "provenance cache header and arithmetic underflow fallback" begin
 for T in (Float32,Float64)
  f=fromU(T[4 1;0 4]);d,k,source,cache=capture_prepare(f,1,T[4,.25])
  f.joint.age-=1
  @test BtranReuse.admit!(f,d,1,k,source,cache)===:row_provenance
  f.joint.age=length(f.updates);f.joint.valid=true;f.joint.slot=2
  @test BtranReuse.admit!(f,d,1,k,source,cache)===:row_provenance
  f.joint.slot=1;f.joint.row[1]=floatmax(T);f.joint.row[2]=nextfloat(zero(T))
  @test BtranReuse.admit!(f,d,1,k,source,cache)===:multiplier_underflow
  f=fromU(T[4 1;0 4]);d,k,source,cache=capture_prepare(f,1,T[4,.25])
  @test ChainFT._exact_original_admission!(f,d,1,k,source)===:accepted
  f.row_columns[1]=copy(f.row_columns[1])
  @test BtranReuse.certificate!(f,d,1,k,source)===:cache_header
  @test !cache.valid
 end
end
@testset "continuous mixed exact and native steps copies and refactor failure" begin
 rng=MersenneTwister(31895);accepted=0;fallbacks=0
 for T in (Float32,Float64),n in (4,9)
  U=Matrix{T}(I,n,n)*T(4);for j in 2:n;U[j-1,j]=T(.5);end
  B=copy(U);f=fromU(U);g=clone_factor(f)
  for step in 1:35
   p=mod(step-1,n)+1;column=copy(B[:,p]);column[p]+=T(2);column[mod(p,n)+1]+=T(.25)
   reason=compare_step(f,g,p,column);accepted+=reason===:accepted;fallbacks+=reason!==:accepted;B[:,p]=column
   rhs=T.(rand(rng,-2:2,n));x=zeros(T,n);y=similar(x)
   JS.forward_solve!(x,f,rhs);JS.forward_solve!(y,g,rhs);@test isequal(x,y)
   JS.transpose_solve!(x,f,rhs);JS.transpose_solve!(y,g,rhs);@test isequal(x,y)
   if step%7==0
    copyf=JS.copy_basis_factorization(f);@test !copyf.joint.valid && copyf.joint.enabled
    @test !Base.mightalias(copyf.joint.row,f.joint.row)&&!Base.mightalias(copyf.joint.rhs,f.joint.rhs)
    JS.forward_solve!(x,copyf,rhs);JS.forward_solve!(y,f,rhs);@test isequal(x,y)
    copyref=clone_factor(copyf);copy_before=digest(f)
    compare_step(copyf,copyref,1,T(2).*B[:,1])
    @test digest(f)==copy_before
    JS.refactorize!(f,B);g=ChainFT.Factor(B)
    @test !f.joint.valid && f.joint.enabled
    snapshot=digest(f);@test_throws Exception JS.refactorize!(f,zeros(T,n,n));@test digest(f)==snapshot
   end
  end
 end
 @test accepted>0
 # Force actual original-quality rejection after a valid capture, then native.
 f=fromU([4.0 1;0 4]);g=clone_factor(f);d,k,source,cache=capture_prepare(f,1,[4.0,.25]);e=copy(d)
 f.joint.row[2]=Inf
 JS.replace_column!(f,d,1;zero_tolerance=1e-12);native_step!(g,e,1);canonical_test(f,g)
 @test f.joint.reason===:nonfinite_row
 for T in (Float32,Float64)
  f=fromU(T[4 1;0 4]);g=clone_factor(f);d,k,source,cache=capture_prepare(f,1,T[4,.25]);e=copy(d)
  f.row_cache.upper_prefix_safe=false;g.row_cache.upper_prefix_safe=false
  JS.replace_column!(f,d,1;zero_tolerance=TOL(T));native_step!(g,e,1);canonical_test(f,g)
  @test f.joint.reason===:upper_invariant
 end
end
@testset "native row swap after exact reuse and original arithmetic fallback" begin
 for T in (Float32,Float64)
  f=fromU(T[4 1;0 4]);g=clone_factor(f)
  @test compare_step(f,g,1,T[.5,1])===:accepted
  @test compare_step(f,g,2,T[1,1])!==:accepted
  @test !isempty(last(f.updates).swapped_rows)
  f=fromU(T[4 1;0 4]);d,k,source,cache=capture_prepare(f,1,T[4,.25])
  prior=get_zero_subnormals()
  try
   set_zero_subnormals(true)
   @test BtranReuse.admit!(f,d,1,k,source,cache)===:arithmetic_environment
  finally
   set_zero_subnormals(prior)
  end
 end
end
persist(joinpath(OUT,BtranReuse.AUDIT ? "btran-audit-unit.toml" : "btran-unit.toml"),Dict("passed"=>true,"btran"=>BtranReuse.report(),"checks"=>copy(BtranReuse.CHECKS)))
