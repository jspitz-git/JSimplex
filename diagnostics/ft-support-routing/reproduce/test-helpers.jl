using Test
function synthetic(n=128;lower=false,dense_upper=false,dense_lower=false,permuted=false)
 U=spdiagm(0=>Float64[isodd(i) ? -2 : 2 for i in 1:n])
 for j in 1:n
  if dense_upper
   for i in 1:j-1;U[i,j]=.25;end
  elseif j%8!=1;U[j-1,j]=.25
  end
 end
 L=spdiagm(0=>ones(n))
 if lower
  for j in 1:n-1
   if dense_lower
    for i in j+1:n;L[i,j]=.25;end
   elseif j%8!=0;L[j+1,j]=isodd(j) ? -.25 : .25
   end
  end
 end
 p=permuted ? reverse(collect(1:n)) : collect(1:n);q=copy(p)
 d=(lower=L,base_row_order=p,scaling=[isodd(i) ? .5 : 2. for i in 1:n],divide_scaling=false,
 upper_ids=[copy(U.rowval[nzrange(U,j)]) for j in 1:n],upper_values=[copy(U.nzval[nzrange(U,j)]) for j in 1:n],upper_order=collect(1:n),upper_positions=collect(1:n),column_order=q,positions=invperm(q),updates=NamedTuple[],compiled_order=collect(1:n),compiled_operations=Tuple{Int,Int,Float64}[],a=zeros(n))
 restore(d)
end
function numeric_digest(f)
 fields=(f.base.lower,f.base.row_order,f.base.scaling,f.base.divide_scaling,
 [(copy(c.indices.ids),copy(c.values)) for c in f.upper],f.upper[1].indices.order.order,
 f.upper[1].indices.order.positions,f.column_order,f.positions,
 [(u.pivot,u.indices,u.multipliers,u.swapped_rows) for u in f.updates])
 io=IOBuffer();serialize(io,fields);bytes2hex(sha256(take!(io)))
end
function initialized!(f)
 fill!(f.work,0.);fill!(f.spike,0.);fill!(f.base.work,0.);f
end
function joint_equal(a,b)
 # Only row/header is written by BTRAN; uninitialized copy scratch isn't evidence.
 all(isequal(getfield(a,k),getfield(b,k)) for k in (:row,:slot,:age,:valid,:enabled,:beta,:reason,:certified_touch))
end
function compare_unit(f,row;alias=:none,dirty=false,candidate=nothing)
 initialized!(f);g=isnothing(candidate) ? JS.copy_basis_factorization(f) : candidate;initialized!(g);n=length(f.work)
 if dirty;f.row_cache.upper_prefix_safe=false;g.row_cache.upper_prefix_safe=false;end
 unit=zeros(n);unit[row]=1.;v=copy(unit)
 x=alias===:spike ? f.spike : alias===:rhs ? unit : zeros(n)
 y=alias===:spike ? g.spike : alias===:rhs ? v : zeros(n)
 before=numeric_digest(f);before_g=numeric_digest(g);SparseRoute.reset!()
 SparseRoute.ENABLED[]=false;JS.transpose_solve!(x,f,JS._unit_transpose_rhs(f,unit,row))
 refcounts=copy(SparseRoute.COUNTS);SparseRoute.reset!()
 SparseRoute.ENABLED[]=true;JS.transpose_solve!(y,g,JS._unit_transpose_rhs(g,v,row))
 counts=copy(SparseRoute.COUNTS)
 @test isequal(x,y)
 @test isequal(f.work,g.work)
 @test isequal(f.spike,g.spike)
 @test isequal(f.base.work,g.base.work)
 @test joint_equal(f.joint,g.joint)
 @test before==numeric_digest(f)&&before_g==numeric_digest(g)
 @test !haskey(SparseRoute.STATES,g)||!SparseRoute.STATES[g].active
 x,f,g,refcounts,counts
end
function original_matrix(f)
 @assert isempty(f.updates)
 n=length(f.work);U=zeros(n,n)
 for j in 1:n,(i,v) in zip(f.upper[j].indices,f.upper[j].values);U[i,j]=v;end
 b=f.base;p=b.row_order
 R=Diagonal(b.divide_scaling ? b.scaling : inv.(b.scaling))*Matrix(b.lower)[invperm(p),:]
 (R*U)[:,invperm(f.column_order)]
end

Base.@noinline function weakfactor()
 f=synthetic(;lower=true);c=SparseRoute.context(f);SparseRoute.ensure_lower!(c,f.base);WeakRef(f)
end
