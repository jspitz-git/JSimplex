const ARM="prototype"
include("load.jl")
using Test,Random
if isfile(joinpath(@__DIR__,"fused-build.jl"));include("fused-build.jl");FusedBuild.install!();end
include("pair.jl");include("light.jl");include("spike.jl");install_spike!();include("btran-exact.jl");BtranReuse.install!()
include("reuse-slim.jl");ReuseSlim.install!()
make_build(B)=isdefined(Main,:FusedBuild) ? FusedBuild.make(B) : ChainFT.Factor(B)
capacity(v)=length(getfield(v,:ref).mem)
@testset "one owned exact initial representation instead of intermediate growth" begin
 for n in (9,31)
  B=sparse(triu(ones(n,n))+I)
  f=make_build(B)
  @test RowValues.exact(f)
  @test sum(capacity(c.indices.ids) for c in f.upper)==sum(length(c.indices.ids) for c in f.upper)
  @test sum(capacity(c.values) for c in f.upper)==sum(length(c.values) for c in f.upper)
  @test sum(capacity,f.row_columns;init=0)==sum(length,f.row_columns;init=0)
 end
end

logical_build(f)=[(collect(c.indices),copy(c.values)) for c in f.upper]
function same_build(a,b)
 @test digest(logical_build(a))==digest(logical_build(b))
 @test a.column_order==b.column_order && a.positions==b.positions
 @test a.row_columns==b.row_columns
 @test digest(a.values_cache.values)==digest(b.values_cache.values)
 @test a.row_cache.upper_prefix_safe==b.row_cache.upper_prefix_safe
 @test digest(a.updates)==digest(b.updates)
 @test RowValues.exact(a)&&RowValues.exact(b)
 @test JS._factor_storage_count(a)==JS._factor_storage_count(b)
end
function ref_from_upper(base,U,q)
 T=eltype(U);n=size(U,1);raw=ChainFT.native(Matrix{T}(I,n,n));raw.base=base
 raw.upper=[JS.PackedUpperColumn{T}(copy(U.rowval[nzrange(U,j)]),copy(U.nzval[nzrange(U,j)])) for j in 1:n]
 raw.column_order=copy(q);raw.positions=invperm(q);JS._invalidate_dense_upper!(raw)
 ChainFT.take_native!(raw)
end
@testset "Float32/64 fused packing preserves all coefficients maps and ownership" begin
 rng=MersenneTwister(94731)
 for T in (Float32,Float64),n in (0,1,9,23)
  U=sparse(triu(T.(rand(rng,-3:3,n,n)))+T(7)*I);q=randperm(rng,n)
  base=ChainFT.native(Matrix{T}(I,n,n)).base
  before=digest((U,q));a=FusedBuild.from_upper(JS._copy_backend(base),U,q)
  b=ref_from_upper(JS._copy_backend(base),U,q);same_build(a,b)
  @test digest((U,q))==before
  @test !Base.mightalias(a.column_order,q) && !Base.mightalias(a.positions,q)
  for col in a.upper
   @test !Base.mightalias(col.values,U.nzval)
   @test !Base.mightalias(col.indices.ids,U.rowval)
  end
  for rid in 1:n
   @test !Base.mightalias(a.values_cache.values[rid],U.nzval)
   @test !Base.mightalias(a.row_columns[rid],U.rowval)
  end
  x=zeros(T,n);y=similar(x);rhs=T.(rand(rng,-2:2,n))
  JS.forward_solve!(x,a,rhs);JS.forward_solve!(y,b,rhs);@test isequal(x,y)
  JS.transpose_solve!(x,a,rhs);JS.transpose_solve!(y,b,rhs);@test isequal(x,y)
  clone=JS.copy_basis_factorization(a);same_build(a,clone)
  n>0 && @test !Base.mightalias(a.upper[1].values,clone.upper[1].values)
  n>0 && @test !Base.mightalias(a.row_columns[1],clone.row_columns[1])
 end
end
@testset "original canonical finite and diagonal conditions including stored zeros" begin
 for T in (Float32,Float64)
  for v in (T(0),-zero(T),T(Inf),T(NaN),T(1e-20))
   U=SparseMatrixCSC(2,2,[1,2,4],[1,1,2],T[1,v,2]);base=ChainFT.native(Matrix{T}(I,2,2)).base
   a=FusedBuild.from_upper(JS._copy_backend(base),U,[2,1]);b=ref_from_upper(JS._copy_backend(base),U,[2,1]);same_build(a,b)
  end
  for v in (T(0),-zero(T),T(Inf),T(NaN),T(1e-20))
   U=SparseMatrixCSC(2,2,[1,2,4],[1,1,2],T[1,1,v]);base=ChainFT.native(Matrix{T}(I,2,2)).base
   a=FusedBuild.from_upper(JS._copy_backend(base),U,[2,1]);b=ref_from_upper(JS._copy_backend(base),U,[2,1]);same_build(a,b)
   @test a.row_cache.upper_prefix_safe==(isfinite(v)&&!iszero(v))
  end
  for rows in ([1,2,1],[1,1,1],[0,1,2])
   U=SparseMatrixCSC(2,2,[1,2,4],rows,T[1,1,1]);base=ChainFT.native(Matrix{T}(I,2,2)).base
   expected=first(rows)==0 ? BoundsError : ArgumentError
   @test_throws expected FusedBuild.from_upper(base,U,[1,2])
   @test_throws expected ref_from_upper(base,U,[1,2])
  end
  U=SparseMatrixCSC(2,2,[1,2,3],[1,1],T[1,2]);base=ChainFT.native(Matrix{T}(I,2,2)).base
  a=FusedBuild.from_upper(JS._copy_backend(base),U,[1,2]);b=ref_from_upper(JS._copy_backend(base),U,[1,2]);same_build(a,b)
  @test !a.row_cache.upper_prefix_safe
 end
end
@testset "same native LU and continuous updates refactors failure atomicity" begin
 rng=MersenneTwister(87231)
 for n in (0,1,7,19)
  B=sparse(Matrix{Float64}(I,n,n));a=make_build(B);b=FusedBuild.original_make(B);same_build(a,b)
  for iteration in 1:(n==0 ? 0 : 21)
   row=mod(iteration-1,n)+1;column=zeros(n);column[row]=2;column[mod(row,n)+1]+=0.25
   x=zeros(n);y=similar(x);JS.forward_solve!(x,a,column);JS.forward_solve!(y,b,column);@test isequal(x,y)
   JS.replace_column!(a,x,row;zero_tolerance=1e-12);JS.replace_column!(b,y,row;zero_tolerance=1e-12)
   same_build(a,b);B[:,row]=column
   rhs=Float64.(rand(rng,-3:3,n));JS.transpose_solve!(x,a,rhs);JS.transpose_solve!(y,b,rhs);@test isequal(x,y)
   if iteration%7==0
    old=a.values_cache;JS.refactorize!(a,B);candidate_b=FusedBuild.original_make(B)
    for name in fieldnames(typeof(b));setfield!(b,name,getfield(candidate_b,name));end
    same_build(a,b);@test a.values_cache!==old
    snapshot=digest(a);fields=map(name->getfield(a,name),fieldnames(typeof(a)))
    @test_throws Exception JS.refactorize!(a,zeros(n,n))
    @test digest(a)==snapshot
    @test all(getfield(a,name)===field for (name,field) in zip(fieldnames(typeof(a)),fields))
   end
  end
 end
 @test_throws DimensionMismatch make_build(ones(2,3))
 @test_throws DimensionMismatch FusedBuild.original_make(ones(2,3))
 backend=JS._factorize_basis(Matrix{Float64}(I,3,3));fallback=FusedBuild.unsupported(Matrix{Float64}(I,3,3),backend,3)
 @test fallback.base.fallback===backend
 @test fallback.base.fallback.factorization===backend.factorization
 @test RowValues.exact(fallback)
 f32=make_build(Matrix{Float32}(I,3,3));old32=FusedBuild.original_make(Matrix{Float32}(I,3,3));same_build(f32,old32)
end
function measured_build(builder,B,count)
 checksum=0.0
 for _ in 1:count
  f=builder(B);checksum+=length(f.work)+(isempty(f.upper) ? 0.0 : f.upper[end].values[end])
 end
 checksum
end
micro=Dict{String,Any}[]
@testset "sparse and dense complete construction allocation blocks" begin
 for dense in (false,true)
  n=dense ? 48 : 256;B=dense ? sparse(triu(ones(n,n))+I) : spdiagm(0=>fill(2.0,n),1=>ones(n-1),7=>fill(0.5,n-7))
  measured_build(FusedBuild.original_make,B,1);measured_build(FusedBuild.make,B,1)
  rows=Dict{String,Any}[]
  for rep in (1,2),candidate in (rep==1 ? (false,true) : (true,false))
   builder=candidate ? FusedBuild.make : FusedBuild.original_make;GC.gc()
   t=@timed measured_build(builder,B,5)
   @test isfinite(t.value)
   push!(rows,Dict("candidate"=>candidate,"repeat"=>rep,"seconds"=>t.time,"gc_seconds"=>t.gctime,
    "compile_seconds"=>t.compile_time,"bytes"=>t.bytes,"allocations"=>Base.gc_alloc_count(t.gcstats),"checksum"=>t.value))
  end
  @test all(r->r["checksum"]==rows[1]["checksum"],rows)
  push!(micro,Dict("dimension"=>n,"dense"=>dense,"calls_per_row"=>5,"rows"=>rows))
 end
end
persist(joinpath(OUT,"build-unit.toml"),Dict("passed"=>true,"micro"=>micro,"source_checks"=>copy(FusedBuild.SOURCE_CHECKS)))
