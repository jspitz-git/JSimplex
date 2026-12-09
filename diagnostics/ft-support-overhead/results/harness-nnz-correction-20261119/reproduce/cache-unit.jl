if !isdefined(Main,:SparseRoute)
 include("load-current.jl");include("route.jl");include("test-helpers.jl")
end
function expected_index(L)
 n=size(L,1);ptr=zeros(Int,n+1)
 for j in 1:n,k in L.colptr[j]+1:L.colptr[j+1]-1;ptr[L.rowval[k]+1]+=1;end
 ptr[1]=1;for i in 1:n;ptr[i+1]+=ptr[i];end
 cols=Vector{Int}(undef,ptr[end]-1);cursor=copy(ptr)
 for j in 1:n,k in L.colptr[j]+1:L.colptr[j+1]-1;i=L.rowval[k];cols[cursor[i]]=j;cursor[i]+=1;end
 ptr,cols
end
function main()
 observed=Ref(-1)
 @testset "L index ownership and warm rebuild reuse" begin
  f=synthetic(;lower=true);c=SparseRoute.context(f)
  @test SparseRoute.ensure_lower!(c,f.base)
  p,a=expected_index(f.base.lower);@test c.ptr==p&&c.cols==a
  ptr=c.ptr;cols=c.cols;old=WeakRef(c.lower)
  SparseRoute.invalidate!(f)
  @test c.lower===nothing&&!c.lower_ok&&isempty(c.cols)
  @test SparseRoute.ensure_lower!(c,f.base)
  @test c.ptr===ptr&&c.cols===cols
  @test c.ptr==p&&c.cols==a
  SparseRoute.invalidate!(f)
  bytes=@allocated SparseRoute.ensure_lower!(c,f.base);observed[]=bytes
  @test bytes<=128
  g=synthetic(;lower=true,dense_lower=true)
  @test SparseRoute.ensure_lower!(c,g.base)
  p,a=expected_index(g.base.lower);@test c.ptr==p&&c.cols==a
  SparseRoute.invalidate!(f);@test SparseRoute.ensure_lower!(c,f.base)
  @test length(c.cols.ref.mem)<=2max(c.n,nnz(f.base.lower)-c.n)
  @test !(c.ptr===f.base.lower.colptr)&&!(c.cols===f.base.lower.rowval)
 end
 persist(joinpath(OUT,"cache-unit.toml"),Dict("passed"=>true,"rebuild_allocated_bytes"=>observed[]))
end
Base.invokelatest(main)
