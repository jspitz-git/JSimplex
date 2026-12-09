# Only the coefficient traversal changes. The original native quality routine,
# initialization, all n enclosures and every acceptance predicate stay intact.
@eval ChainFT begin
struct SparseUpperView{T,F} <: AbstractMatrix{T}
 factor::F
 first::Int
end
SparseUpperView(f,k)=SparseUpperView{eltype(f.work),typeof(f)}(f,k)
Base.size(v::SparseUpperView)=size(UpperView(v.factor))
Base.getindex(v::SparseUpperView,i::Int,j::Int)=JS._upper_value(v.factor.upper[j],i)
@inline function sparse_row_components!(s,f,x,i,physical_row)
 entries=f.row_columns[physical_row]
 for cid in entries
  j=f.positions[cid];col=f.upper[j];slot,a=JS._upper_entry(col,i)
  @static if AUDIT_WORK
   @assert slot<=length(col.indices) && col.indices[slot]==i
  end
  JS._compensated_quality_term!(s,a,x[i],j)
 end
 @static if AUDIT_WORK
  tally(:sparse_quality_entries,length(entries));tally(:sparse_quality_rows)
 end
 nothing
end
function JS._compensated_transpose_components!(s,v::SparseUpperView{T},x) where T<:Union{Float32,Float64}
 f=v.factor;order=f.upper[v.first].indices.order
 sparse_row_components!(s,f,x,v.first,order.order[v.first])
 # eligibility! fills these indices in increasing logical row order. Within
 # each target column this is exactly the original packed-column term order.
 for i in f.joint.indices;sparse_row_components!(s,f,x,i,order.order[i]);end
 nothing
end
const ORACLE32=AUDIT_WORK ? Ref{Union{Nothing,JS.SolveQualityScratch{Float32,Float32}}}(nothing) : nothing
const ORACLE64=AUDIT_WORK ? Ref{Union{Nothing,JS.SolveQualityScratch{Float64,Float64}}}(nothing) : nothing
function same_quality(a,b)
 isnothing(a)&&return isnothing(b)
 !isnothing(b) && typeof(a)===typeof(b) && all(n->isequal(getfield(a,n),getfield(b,n)),fieldnames(typeof(a)))
end
function prepare_oracle!(c)
 T=eltype(c.mu);store=T===Float32 ? ORACLE32 : ORACLE64;n=length(c.mu)
 if isnothing(store[]) || length(store[].residual)!=n;store[]=JS.SolveQualityScratch(T,n);end
 full=store[]
 # Preserve ALL pre-call fields, including unsupported arithmetic paths that
 # return before initialization. This copy is diagnostic only.
 for name in fieldnames(typeof(full))
  src=getfield(c.quality,name);dst=getfield(full,name);resize!(dst,length(src));copyto!(dst,src)
 end
 nothing
end
function verify_quality!(c,f,q,policy)
 full=(eltype(c.mu)===Float32 ? ORACLE32 : ORACLE64)[]
 expected=JS._compensated_solve_quality!(full,UpperView(f),c.mu,c.rhs,policy,true)
 @assert same_quality(q,expected) "sparse/full transform certificate differs"
 for name in fieldnames(typeof(full))
  @assert isequal(getfield(full,name),getfield(c.quality,name)) ("sparse/full scratch differs",name)
 end
 tally(:quality_oracle_checks)
 nothing
end
function transformation_quality!(c,f,k,policy)
 @static if AUDIT_WORK;prepare_oracle!(c);end
 # Micro evidence: binary lookups lose on dense support. This exact selector
 # changes traversal only, never an acceptance predicate or tolerance.
 if length(c.indices)+1 < length(c.mu)÷32
  tally(:quality_sparse_calls)
  q=JS._compensated_solve_quality!(c.quality,SparseUpperView(f,k),c.mu,c.rhs,policy,true)
 else
  tally(:quality_full_fallbacks)
  @static if AUDIT_WORK;tally(:full_quality_fallback_entries,sum(col->length(col.values),f.upper;init=0));end
  q=JS._compensated_solve_quality!(c.quality,UpperView(f),c.mu,c.rhs,policy,true)
 end
 @static if AUDIT_WORK;verify_quality!(c,f,q,policy);end
 q
end
end
