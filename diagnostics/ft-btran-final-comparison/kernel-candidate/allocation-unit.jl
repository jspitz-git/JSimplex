const ARM="prototype"
include("load.jl");using Test
# Candidate installation will be invoked here only after the RED reproduction.
const C=ChainFT
function elimination_cycle!(f,z)
 copyto!(f.spike,z)
 i,m,s=C.cached_eliminate!(f.values_cache,f,1,length(z))
 u=JS.ForrestTomlinUpdate{eltype(z)}(1,i,m,s)
 JS._clear_triangular_update!(u);push!(f.recycled_updates,u)
 nothing
end
function elimination_allocations(f,z)
 elimination_cycle!(f,z);GC.gc()
 @timed for _ in 1:20;elimination_cycle!(f,z);end
end
function setters!(f,::Type{T},reps) where T
 for _ in 1:reps
  C.cached_setvalue!(f.values_cache,f,4,1,T(.5))
  C.cached_setvalue!(f.values_cache,f,4,1,T(.25))
 end
 nothing
end
function setter_allocations(f,::Type{T}) where T
 setters!(f,T,10);GC.gc();@timed setters!(f,T,1000)
end
rows=Dict[]
@testset "All allocation regressions" begin
@testset "Cached elimination does not box order per eliminated row" begin
 for T in (Float32,Float64)
  n=64;f=C.Factor(Matrix{T}(I,n,n));z=fill(T(.125),n)
  t=elimination_allocations(f,z)
  println(T," elimination bytes=",t.bytes," allocations=",Base.gc_alloc_count(t.gcstats));flush(stdout)
  push!(rows,Dict("type"=>string(T),"stage"=>"eliminate","bytes"=>t.bytes,"allocations"=>Base.gc_alloc_count(t.gcstats),"seconds"=>t.time))
  @test t.bytes<=20*64
  @test RowValues.exact(f)
  @test f.column_order==collect(1:n) && f.positions==collect(1:n)
 end
end
@testset "Cached repeated setter does not box order per call" begin
 for T in (Float32,Float64)
  f=C.Factor(Matrix{T}(I,4,4));C.cached_setvalue!(f.values_cache,f,4,1,T(.25))
  t=setter_allocations(f,T)
  println(T," setter bytes=",t.bytes," allocations=",Base.gc_alloc_count(t.gcstats));flush(stdout)
  push!(rows,Dict("type"=>string(T),"stage"=>"setter","bytes"=>t.bytes,"allocations"=>Base.gc_alloc_count(t.gcstats),"seconds"=>t.time))
  @test t.bytes==0
  @test RowValues.exact(f) && JS._upper_value(f.upper[4],1)==T(.25)
 end
end
end
# Numeric branches compared with an exact renamed original before optimization.
saved=deepcopy(e);signature(saved).args[1]=:_order_saved_transpose!
@assert saved.args[2]==e.args[2];Core.eval(JS,saved)
function failure(f)
 try;f();return ("no-error","")
 catch error;return (string(typeof(error)),sprint(showerror,error))
 end
end
@testset "Order maps retain ownership and empty consumer error" begin
 for T in (Float32,Float64)
  f=C.Factor(Matrix{T}(I,5,5));o=OrderUnbox.required_order(f.upper);g=JS.copy_basis_factorization(f)
  @test o.order===JS._upper_order(f.upper).order && o.positions===JS._upper_order(f.upper).positions
  @test OrderUnbox.required_order(g.upper).order!==o.order
  @test OrderUnbox.required_order(g.upper).positions!==o.positions
  @test RowValues.exact(f)&&RowValues.exact(g)
  JS.refactorize!(f,Matrix{T}(I,7,7))
  @test OrderUnbox.required_order(f.upper).order!==o.order && length(o.order)==5
  @test OrderUnbox.required_order(f.upper).positions!==o.positions
  @test length(OrderUnbox.required_order(g.upper).order)==5
  old=f.upper;oldorder=OrderUnbox.required_order(old)
  @test_throws Exception JS.refactorize!(f,zeros(T,7,7))
  @test f.upper===old && OrderUnbox.required_order(f.upper).order===oldorder.order
  @test RowValues.exact(f)
  upper=JS.PackedUpperColumn{T,JS.UpperRowIndices}[]
  @test failure(()->JS._upper_order(upper).order)==failure(()->OrderUnbox.required_order(upper))
 end
end
@testset "Original transpose empty nonempty guards and signed outputs" begin
 for T in (Float32,Float64),n in (0,5)
  f=C.Factor(Matrix{T}(I,n,n));g=JS.copy_basis_factorization(f)
  for rhs in (fill(T(.25),n),fill(T(-0.0),n),fill(T(NaN),n))
   a=zeros(T,n);b=zeros(T,n)
   JS._order_saved_transpose!(a,f,rhs);JS.transpose_solve!(b,g,rhs)
   @test isequal(a,b)
  end
  @test failure(()->JS._order_saved_transpose!(f.work,f,zeros(T,n)))==failure(()->JS.transpose_solve!(g.work,g,zeros(T,n)))
  @test failure(()->JS._order_saved_transpose!(zeros(T,n+1),f,zeros(T,n)))==failure(()->JS.transpose_solve!(zeros(T,n+1),g,zeros(T,n)))
  @test RowValues.exact(f)&&RowValues.exact(g)
 end
 @test ORDER_OPTIMIZED && length(ORDER_SOURCE_CHECKS)==5 && all(values(ORDER_SOURCE_CHECKS))
end
persist(joinpath(OUT,"allocation-unit.toml"),Dict("passed"=>true,"rows"=>rows))
