const ARM="prototype"
include("load.jl")
include("fused-build.jl");FusedBuild.install!()
include("pair.jl");include("light.jl");include("spike.jl");install_spike!();include("btran-exact.jl");BtranReuse.install!()
include("reuse-slim.jl");ReuseSlim.install!()
using Test,Random
@testset "Owned coefficient rows exist and match authoritative U" begin
 for T in (Float32,Float64)
  f=ChainFT.Factor(Matrix{T}(I,4,4))
  @test hasproperty(f,:values_cache)
  if hasproperty(f,:values_cache)
   @test f.values_cache.valid
   @test RowValues.exact(f)
  end
 end
end
const C=ChainFT
logical(f)=[(collect(c.indices),copy(c.values)) for c in f.upper]
function same(a,b)
 @test digest(logical(a))==digest(logical(b))
 @test a.column_order==b.column_order && a.positions==b.positions
 @test digest(a.updates)==digest(b.updates)
 @test JS._factor_storage_count(a)==JS._factor_storage_count(b)
 @test isequal(JS._factor_growth_measure(a),JS._factor_growth_measure(b))
end
function index_ok(f)
 n=length(f.upper)
 all(f.row_columns[rid]==sort!([f.column_order[j] for j in 1:n if rid in f.upper[j].indices.ids]) for rid in 1:n)
end
function solves(a,b,rhs,row)
 T=eltype(rhs);n=length(rhs);x=zeros(T,n);y=zeros(T,n)
 JS.forward_solve!(x,a,rhs);JS.forward_solve!(y,b,rhs);@test isequal(x,y)
 JS.transpose_solve!(x,a,rhs);JS.transpose_solve!(y,b,rhs);@test isequal(x,y)
 unit=zeros(T,n);unit[row]=1
 JS.transpose_solve!(x,a,JS._unit_transpose_rhs(a,unit,row));JS.transpose_solve!(y,b,JS._unit_transpose_rhs(b,unit,row));@test isequal(x,y)
end
function step!(a,b,column,row)
 T=eltype(column);x=zeros(T,length(column));y=similar(x)
 JS.forward_solve!(x,a,column);JS.forward_solve!(y,b,column);@test isequal(x,y)
 JS.replace_column!(a,x,row;zero_tolerance=T(1e-12));JS.replace_column!(b,y,row;zero_tolerance=T(1e-12))
 same(a,b);@test index_ok(a)
end
@testset "Float32/64 consecutive updates, swaps, refactors, prepared hits and misses" begin
 rng=MersenneTwister(932751);swaps=0
 for T in (Float32,Float64),n in (3,7)
  base=C.native(Matrix{T}(I,n,n));U=Matrix{T}(I,n,n)
  for j in 2:n;U[j-1,j]=T(2);end
  for j in 1:n;base.upper[j]=JS._packed_column(Vector(U[:,j]));end
  JS._invalidate_dense_upper!(base);a=C.Factor(C.Owner(deepcopy(base)));b=deepcopy(base);B=copy(U)
  for iteration in 1:42
   row=mod(iteration-1,n)+1;column=zeros(T,n)
   column[row]=T(2);column[mod(row,n)+1]=T(iteration%2==0 ? .25 : -.25)
   iteration==1 && (column.=T.(collect(1:n)))
   if iseven(iteration);JS._invalidate_prepared_spikes!(a);JS._invalidate_prepared_spikes!(b);end
   step!(a,b,column,row);swaps+=length(last(a.updates).swapped_rows);B[:,row]=column
   @test RowValues.exact(a)
   solves(a,b,T.(rand(rng,-3:3,n)),row)
   if iteration%7==0
    old=a.values_cache;JS.refactorize!(a,B);JS.refactorize!(b,B);same(a,b)
    @test isempty(a.updates)&&index_ok(a)&&RowValues.exact(a)
    @test a.values_cache!==old
    solves(a,b,ones(T,n),row)
   end
  end
 end
 @test swaps>0
 @test RowValues.READS[]>0
end
@testset "Owned values, rollback copy and refactor publish independent arrays" begin
 for T in (Float32,Float64)
  a=C.Factor(Matrix{T}(I,5,5));x=JS.copy_basis_factorization(a)
  @test RowValues.exact(x) && x.values_cache!==a.values_cache
  @test all(x.values_cache.values[i]!==a.values_cache.values[i] for i in 1:5)
  @test JS._upper_order(x.upper)!==JS._upper_order(a.upper)
  @test !any(t->t<:C.Factor,fieldtypes(typeof(a.values_cache)))
  before=digest((logical(x),x.values_cache.values));a.values_cache.values[1][1]=T(9)
  @test digest((logical(x),x.values_cache.values))==before
  RowValues.invalidate!(a,:raw_test_mutation)
  JS.refactorize!(a,Matrix{T}(I,5,5));@test RowValues.exact(a)
  old=a.values_cache;oldU=a.upper
  @test_throws Exception JS.refactorize!(a,zeros(T,5,5))
  @test a.upper===oldU && a.values_cache===old && RowValues.exact(a)
  # A transaction rollback chooses the independently copied original factor.
  b=C.native(Matrix{T}(I,5,5));col=T[2,.25,0,0,0];step!(a,b,col,1)
  @test digest((logical(x),x.values_cache.values))==before
  @test RowValues.exact(x)
 end
end
@testset "Insert overwrite delete cancellation signed zero nonfinite preserve U bits" begin
 for T in (Float32,Float64)
  f=C.Factor(Matrix{T}(I,5,5));c=f.values_cache
  for (j,r,v) in ((5,1,T(.25)),(5,1,T(-.5)),(5,2,T(Inf)),(5,2,T(NaN)),(5,1,T(-0.0)),(5,2,T(0)))
   C.cached_setvalue!(c,f,j,r,v);@test RowValues.exact(f)
  end
  @test !f.row_cache.upper_prefix_candidate
  # Build can encounter stored signed zero; its exact sign must be copied.
  col=f.upper[5];pushfirst!(col.indices,1);pushfirst!(col.values,T(-0.0));C.build_index!(f)
  @test RowValues.exact(f)
  @test signbit(f.values_cache.values[JS._upper_order(f.upper).order[1]][end])
  c=f.values_cache;C.cached_setvalue!(c,f,5,1,T(0));@test RowValues.exact(f)
 end
end
@testset "Invalid token/header private APIs and exceptions force original lookup" begin
 for T in (Float32,Float64)
  for reason in (:explicit,:header,:upper,:age,:setter,:rotate,:joint)
   a=C.Factor(Matrix{T}(I,4,4));b=C.native(Matrix{T}(I,4,4))
   if reason===:explicit;RowValues.invalidate!(a)
   elseif reason===:header;a.row_columns[1]=copy(a.row_columns[1]);@test isnothing(RowValues.row(a.values_cache,a,1))
   elseif reason===:upper;a.upper=copy(a.upper);@test isnothing(RowValues.acquire(a))
   elseif reason===:age;a.values_cache.age=-2;@test isnothing(RowValues.acquire(a))
   elseif reason===:setter;C.setvalue!(a,4,1,T(.25));JS._set_upper_value!(b.upper[4],1,T(.25));resize!(b.row_columns,4);for i in 1:4;b.row_columns[i]=Int[];end;JS._rebuild_row_columns!(b.row_columns,b.upper)
   elseif reason===:rotate
    # Direct rotation is an unsupported numerical sequence, inspect invalidation only.
    a.spike.=T[1,0,0,0];JS._rotate_columns!(a,1);@test !a.values_cache.valid;continue
   elseif reason===:joint
    # The exact root is compatible; the legacy PRIVATE joint mutator still
    # invalidates. Apply an identity replacement to both factors before testing.
    a.spike.=T[1,0,0,0];a.joint.beta=one(T);empty!(a.joint.indices)
    C.joint_update!(a,1);JS.replace_column!(b,T[1,0,0,0],1;zero_tolerance=T(1e-12))
    @test isnothing(RowValues.acquire(a))
   end
   @test !a.values_cache.valid
   step!(a,b,T[2,.25,0,0],1);@test !a.values_cache.valid
   solves(a,b,ones(T,4),1)
   C.build_index!(a);@test RowValues.exact(a)
  end
  a=C.Factor(Matrix{T}(I,3,3));before=digest(logical(a))
  @test_throws ArgumentError JS.replace_column!(a,ones(T,3),1;zero_tolerance=T(NaN))
  @test !a.values_cache.valid && digest(logical(a))==before
  # Corrupt an ID list: failure after some outgoing deletions must invalidate.
  a=C.Factor(Matrix{T}(I,3,3));C.cached_setvalue!(a.values_cache,a,2,1,T(.25));empty!(a.row_columns[2])
  @test_throws AssertionError JS.replace_column!(a,T[1,1,0],2)
  @test !(2 in a.row_columns[1])
  @test !a.values_cache.valid
  # Stale coefficient deliberately injected: oracle must throw, never recover numerically.
  a=C.Factor(Matrix{T}(I,3,3));a.values_cache.values[1][1]=T(7)
  @test_throws JS.DiagnosticObserverFailure RowValues.value(a.values_cache,a,1,1,a.values_cache.values[1],1)
  @test !a.values_cache.valid
 end
end
@testset "Rebuild exception and weak lifetime do not expose or retain owners" begin
 for T in (Float32,Float64)
  f=C.Factor(Matrix{T}(I,3,3));col=f.upper[2]
  pushfirst!(col.indices,3);pushfirst!(col.values,T(1))
  @test_throws ArgumentError C.build_index!(f)
  @test !f.values_cache.valid
  deleteat!(col.indices,1);deleteat!(col.values,1);C.build_index!(f);@test RowValues.exact(f)
  RowValues.invalidate!(f);clone=JS.copy_basis_factorization(f);@test RowValues.exact(clone)
 end
 function owner_lifetime()
  f=C.Factor(Matrix{Float64}(I,3,3));WeakRef(f),f.values_cache
 end
 weak,owned=owner_lifetime();GC.gc();GC.gc()
 @test isnothing(weak.value)
 @test length(owned.values)==3
 @test all(isequal([1.0]),owned.values)
end
@testset "Build vectors have exact owned capacity Float32/64" begin
 for T in (Float32,Float64)
  f=C.Factor(Matrix{T}(I,7,7))
  for j in 2:7, row in 1:j-1;C.cached_setvalue!(f.values_cache,f,j,row,T(.25));end
  C.build_index!(f)
  @test RowValues.exact(f)
  for v in f.values_cache.values
   @test length(getfield(v,:ref).mem)==length(v)
  end
 end
end
@testset "Sized copy/refactor capacity and failure before publication" begin
 for T in (Float32,Float64)
  f=C.Factor(Matrix{T}(I,9,9));old=f.values_cache
  B=Matrix{T}(I,9,9)
  for j in 2:9, i in 1:j-1;B[i,j]=T(.125);end
  JS.refactorize!(f,B);copyf=JS.copy_basis_factorization(f)
  @test RowValues.exact(f)&&RowValues.exact(copyf)
  @test f.values_cache!==old&&copyf.values_cache!==f.values_cache
  @test all(copyf.values_cache.values[i]!==f.values_cache.values[i] for i in 1:9)
  for g in (f,copyf),v in g.values_cache.values
   @test length(getfield(v,:ref).mem)==length(v)
  end
  # A malformed original input fails its original validation before new fill.
  old=f.values_cache;before=digest(old.values);col=f.upper[2]
  pushfirst!(col.indices,9);pushfirst!(col.values,T(1))
  @test_throws ArgumentError C.build_index!(f)
  @test f.values_cache===old && !old.valid && digest(old.values)==before
  deleteat!(col.indices,1);deleteat!(col.values,1);C.build_index!(f)
  @test RowValues.exact(f)
  # An inconsistent private fill attempt never publishes its partial buffers.
  RowValues.invalidate!(f);old=f.values_cache;before=digest(old.values)
  empty!(f.row_columns[1])
  @test_throws BoundsError RowValues.exact_build(f)
  @test f.values_cache===old&&!old.valid&&digest(old.values)==before
  C.build_index!(f);@test RowValues.exact(f)
 end
end
persist(joinpath(OUT,"unit.toml"),Dict("passed"=>true,"oracle_reads"=>RowValues.READS[],"source_inverses"=>copy(ROW_INVERSES)))
