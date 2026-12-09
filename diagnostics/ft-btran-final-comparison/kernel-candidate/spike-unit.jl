const ARM="prototype"
include("load.jl");include("pair.jl");include("light.jl")
include("spike.jl");install_spike!()
include("fused-build.jl");FusedBuild.install!()
include("btran-exact.jl");BtranReuse.install!()
include("reuse-slim.jl");ReuseSlim.install!()
using Test,Random
function prepared_entry(f,d)
 only([e for e in f.row_cache.prepared.entries if e.destination===d])
end
@testset "borrow owned prepared spike without copying numerical scratch" begin
 for T in (Float32,Float64)
  n=7;f=ChainFT.Factor(Matrix{T}(I,n,n));d=zeros(T,n)
  JS.forward_solve!(d,f,T.(1:n));e=prepared_entry(f,d);cache=RowValues.acquire(f)
  fill!(f.spike,T(123));before=copy(f.spike)
  p,source=SpikeDirect.prepare_for_test(f,d,1,T(1e-7),cache)
  @test p==1
  @test source===e.spike
  @test isequal(f.spike,before)
  @test isequal(source,T.(1:n))
 end
end

const CF=ChainFT
bitsame(a,b)=length(a)==length(b)&&all(RowValues.samebits(a[i],b[i]) for i in eachindex(a))
logicalU(f)=[(collect(c.indices),copy(c.values)) for c in f.upper]
@testset "consecutive updates, misses, row swaps, refactors and owned packed buffers" begin
 swaps=0
 for T in (Float32,Float64),n in (3,7)
  B=Matrix{T}(I,n,n)
  for j in 2:n;B[j-1,j]=T(2);end
  a=CF.Factor(B);b=CF.Factor(B)
  for iteration in 1:42
   row=mod(iteration-1,n)+1;column=zeros(T,n)
   column[row]=T(2);column[mod(row,n)+1]=T(iseven(iteration) ? .25 : -.25)
   iteration==1&&(column.=T.(1:n))
   x=zeros(T,n);y=zeros(T,n)
   JS.forward_solve!(x,a,column);JS.forward_solve!(y,b,column);@test bitsame(x,y)
   if iteration%3==0
    for _ in 1:2
     JS._ordinary_forward_solve!(zeros(T,n),a,ones(T,n))
     JS._ordinary_forward_solve!(zeros(T,n),b,ones(T,n))
    end
   end
   owned=[(e.spike,copy(e.spike)) for e in a.row_cache.prepared.entries]
   JS.replace_column!(a,x,row;zero_tolerance=T(1e-12))
   CF.saved_replace_column!(b,y,row;zero_tolerance=T(1e-12))
   @test digest(logicalU(a))==digest(logicalU(b))
   @test digest(a.updates)==digest(b.updates)
   @test a.column_order==b.column_order && a.positions==b.positions
   @test RowValues.exact(a)&&RowValues.exact(b)
   @test all(bitsame(v,old) for (v,old) in owned)
   @test all(v!==c.values for (v,_) in owned for c in a.upper)
   swaps+=length(last(a.updates).swapped_rows);B[:,row]=column
   rhs=T.(1:n);u=zeros(T,n);v=zeros(T,n)
   JS.forward_solve!(u,a,rhs);JS.forward_solve!(v,b,rhs);@test bitsame(u,v)
   JS.transpose_solve!(u,a,rhs);JS.transpose_solve!(v,b,rhs);@test bitsame(u,v)
   if iteration%7==0
    JS.refactorize!(a,B);JS.refactorize!(b,B)
    @test isempty(a.updates)&&RowValues.exact(a)
   end
  end
 end
 @test swaps>0
end
function case(T)
 f=CF.Factor(Matrix{T}(I,5,5));d=zeros(T,5);JS.forward_solve!(d,f,T[1,0,.25,0,2]);f,d
end
@testset "identity and exact direction comparison retain original fallbacks" begin
 for T in (Float32,Float64),kind in (:changed,:signedzero,:equal_copy,:view,:evicted,:invalid_values,:nan,:inf)
  f,d=case(T);g,e=case(T)
  if kind===:changed;d[3]=nextfloat(d[3]);e[3]=nextfloat(e[3])
  elseif kind===:signedzero;d[2]=-d[2];e[2]=-e[2]
  elseif kind===:equal_copy;d=copy(d);e=copy(e)
  elseif kind===:view;d=@view(d[:]);e=@view(e[:])
  elseif kind===:evicted;JS._invalidate_prepared_spikes!(f);JS._invalidate_prepared_spikes!(g)
  elseif kind===:invalid_values;RowValues.invalidate!(f,:unit);RowValues.invalidate!(g,:unit)
  elseif kind===:nan;d[3]=T(NaN);e[3]=T(NaN)
  elseif kind===:inf;d[3]=T(Inf);e[3]=T(Inf)
  end
  p,source=SpikeDirect.prepare_for_test(f,d,1,T(1e-7),RowValues.acquire(f))
  q=JS._prepare_spike!(g,e,1,T(1e-7))
  @test p==q&&source===f.spike
  @test bitsame(source,g.spike)
 end
end
function captured_error(fn)
 try;fn();nothing
 catch e;(typeof(e),sprint(showerror,e));end
end
@testset "original guard order and error messages" begin
 for T in (Float32,Float64)
  for (pivot,tol,wrongsize) in ((1,T(NaN),false),(1,T(-1),false),(0,T(0),false),(6,T(0),false),(1,T(0),true))
   f,d=case(T);g,e=case(T);wrongsize&&(d=d[1:4];e=e[1:4])
   a=captured_error(()->SpikeDirect.prepare_for_test(f,d,pivot,tol,RowValues.acquire(f)))
   b=captured_error(()->JS._prepare_spike!(g,e,pivot,tol))
   @test a==b&&a!==nothing
  end
  f,d=case(T);d[1]=zero(T)
  @test captured_error(()->SpikeDirect.prepare_for_test(f,d,1,T(0),RowValues.acquire(f)))==captured_error(()->JS._prepare_spike!(f,d,1,T(0)))
 end
end
@testset "copy/refactor independence and conservative malformed aliases" begin
 for T in (Float32,Float64)
  f,d=case(T);e=prepared_entry(f,d);before=copy(e.spike)
  x=JS.copy_basis_factorization(f)
  p,source=SpikeDirect.prepare_for_test(x,copy(d),1,T(1e-7),RowValues.acquire(x))
  @test source===x.spike&&bitsame(e.spike,before)
  JS.refactorize!(f,Matrix{T}(I,5,5))
  @test isnothing(f.row_cache.prepared)
  p,source=SpikeDirect.prepare_for_test(f,d,1,T(1e-7),RowValues.acquire(f));@test source===f.spike
  f,d=case(T);oldU=f.upper;oldC=f.values_cache
  @test_throws Exception JS.refactorize!(f,zeros(T,5,5))
  @test f.upper===oldU&&f.values_cache===oldC
  @test last(SpikeDirect.prepare_for_test(f,d,1,T(1e-7),RowValues.acquire(f)))===prepared_entry(f,d).spike
  f,d=case(T);e=prepared_entry(f,d);e.spike=f.spike;fill!(f.spike,T(2))
  @test last(SpikeDirect.prepare_for_test(f,d,1,T(1e-7),RowValues.acquire(f)))===f.spike
  f,d=case(T);e=prepared_entry(f,d);e.spike=T[1,2]
  @test last(SpikeDirect.prepare_for_test(f,d,1,T(1e-7),RowValues.acquire(f)))===f.spike
 end
end
@testset "packed destination alias keeps original complete-update behavior" begin
 for T in (Float32,Float64)
  n=5;f=CF.Factor(Matrix{T}(I,n,n));g=CF.Factor(Matrix{T}(I,n,n))
  for a in (f,g)
   c=RowValues.acquire(a)
   for row in 1:n-1;CF.cached_setvalue!(c,a,n,row,T(row)/T(n));end
   JS._invalidate_dense_upper!(a)
  end
  d=zeros(T,n);e=zeros(T,n);JS.forward_solve!(d,f,ones(T,n));JS.forward_solve!(e,g,ones(T,n))
  prepared_entry(f,d).spike=f.upper[n].values
  prepared_entry(g,e).spike=g.upper[n].values
  @test length(f.upper[n].values)==n
  p,source=SpikeDirect.prepare_for_test(f,d,n,T(1e-7),RowValues.acquire(f))
  @test p==n&&source===f.spike
  JS.replace_column!(f,d,n;zero_tolerance=T(1e-7))
  CF.saved_replace_column!(g,e,n;zero_tolerance=T(1e-7))
  @test digest(logicalU(f))==digest(logicalU(g))
  @test digest(f.updates)==digest(g.updates)
  @test RowValues.exact(f)&&RowValues.exact(g)
 end
end
function prep_loop(f,d,p,n,direct)
 checksum=0.0
 for i in 1:n
  if direct
   k=JS._sd_validate_spike!(f,d,p,1e-7);source=JS._sd_source_spike!(f,d,k,p,1e-7)
  else
   k=JS._prepare_spike!(f,d,p,1e-7);source=f.spike
  end
  checksum+=Float64(source[mod(i-1,length(source))+1])+k
 end
 checksum
end
measure_prep(f,d,p,direct)=@timed prep_loop(f,d,p,2000,direct)
micro=Dict{String,Any}[]
@testset "allocation and sparse/dense preparation blocks" begin
 rng=MersenneTwister(710952)
 for T in (Float32,Float64),dense in (false,true)
  n=dense ? 64 : 1024
  B=dense ? triu(T.(rand(rng,n,n)))+T(4)*I : Matrix{T}(I,n,n)
  f=CF.Factor(B);g=CF.Factor(B);d=zeros(T,n);e=zeros(T,n);rhs=ones(T,n)
  JS.forward_solve!(d,f,rhs);JS.forward_solve!(e,g,rhs);p=argmax(abs.(d))
  prep_loop(f,d,p,10,true);prep_loop(g,e,p,10,false)
  rows=Dict{String,Any}[]
  for (repeat,order) in ((1,(false,true)),(2,(true,false)))
   for direct in order
    GC.gc();t=measure_prep(direct ? f : g,direct ? d : e,p,direct)
    println("PREP ",T," dense=",dense," direct=",direct," bytes=",t.bytes," alloc=",Base.gc_alloc_count(t.gcstats));flush(stdout)
    @test t.bytes==0&&Base.gc_alloc_count(t.gcstats)==0
    push!(rows,Dict("repeat"=>repeat,"direct"=>direct,"checksum"=>t.value,"seconds"=>t.time,"bytes"=>t.bytes,"allocations"=>Base.gc_alloc_count(t.gcstats),"compile_seconds"=>t.compile_time,"gc_seconds"=>t.gctime))
   end
  end
  @test length(unique(x["checksum"] for x in rows))==1
  push!(micro,Dict("precision"=>string(T),"dense"=>dense,"dimension"=>n,"rows"=>rows))
 end
end
persist(joinpath(OUT,"spike-unit.toml"),Dict("passed"=>true,"source_checks"=>copy(SPIKE_SOURCE_CHECKS),"micro"=>micro))
