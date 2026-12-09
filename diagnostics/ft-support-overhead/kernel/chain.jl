# Process-local continuous manager. Numerical source helpers are reused below.
module ChainFT
using JSimplex,LinearAlgebra
const JS=JSimplex
include("cache.jl")
mutable struct Factor{T<:Real,F} <: JS.AbstractTriangularBasisFactorization{T}
 base::F
 upper::Vector{JS.PackedUpperColumn{T,JS.UpperRowIndices}}
 column_order::Vector{Int}
 positions::Vector{Int}
 updates::Vector{JS.ForrestTomlinUpdate{T}}
 work::Vector{T}
 spike::Vector{T}
 row_columns::Vector{Vector{Int}}
 recycled_updates::Vector{JS.ForrestTomlinUpdate{T}}
 shared_update_count::Int
 sparse::Union{Nothing,JS.SparseBasisWorkspace{T}}
 row_cache::JS.TriangularRowCache{T}
 support::Vector{Int}
 seen::BitVector
 affected::Vector{Int}
 marks::Vector{Int}
 epoch::Int
 joint::JointCache{T}
end
mutable struct Owner{F}
 value::Union{Nothing,F}
end
Owner(f)=Owner{typeof(f)}(f)
function take!(o::Owner)
 f=o.value;isnothing(f)&&throw(ArgumentError("factor ownership already consumed"));o.value=nothing;f
end
function build_index!(f)
 n=length(f.upper);old=length(f.row_columns);finite=true
 resize!(f.row_columns,n)
 for i in 1:n
  if i<=old;empty!(f.row_columns[i]);else;f.row_columns[i]=Int[];end
 end
 # Increasing stable basis slots make every incidence list sorted by construction.
 for cid in 1:n
  j=f.positions[cid];col=f.upper[j];prev=0
  for slot in eachindex(col.indices)
   row=col.indices[slot];prev<row<=j||throw(ArgumentError("noncanonical input upper"));prev=row
   finite &= isfinite(col.values[slot])
   push!(f.row_columns[col.indices.ids[slot]],cid)
  end
  d=JS._upper_diagonal(col,j);finite &= isfinite(d)&&!iszero(d)
 end
 f.row_cache.upper_prefix_safe=finite
 f
end
function from_parts(base,upper,q,pos,updates,work,spike,rows,recycled,shared,sparse,cache;enabled=ENABLED[],joint_cache=nothing)
 T=eltype(work);T in (Float32,Float64)||throw(ArgumentError("native Float32/64 experiment only"))
 isnothing(sparse)||throw(ArgumentError("indexed/sparse cache outside experiment"))
 n=length(upper)
 f=Factor(base,upper,q,pos,updates,work,spike,rows,recycled,shared,sparse,cache,Int[],falses(n),Int[],zeros(Int,n),0,select_joint(T,n,enabled,joint_cache))
 build_index!(f)
end
function take_native!(f::JS.ForrestTomlinFactorization{T};joint_cache=nothing) where T
 order=JS.UpperRowOrder(length(f.upper))
 upper=[JS.PackedUpperColumn{T}(JS.UpperRowIndices(c.indices,order),c.values) for c in f.upper]
 from_parts(f.base,upper,f.column_order,f.positions,f.updates,f.work,f.spike,f.row_columns,
  f.recycled_updates,f.shared_update_count,f.sparse,f.row_cache;joint_cache)
end
Factor(o::Owner)=take_native!(take!(o))
function Factor(f::JS.ForrestTomlinFactorization)
 (f.base isa Union{JS.DenseLUBackend,JS.Float32LUBackend} || (f.base isa JS.TrialLowerBackend && isnothing(f.base.fallback)))||
  throw(ArgumentError("default copy requires Julia-owned backend"))
 take_native!(deepcopy(f))
end
native(B::AbstractMatrix{Float64})=JS._trial_direct_factor(JS.ForrestTomlinFactorization,B)
native(B::AbstractMatrix{Float32})=JS.ForrestTomlinFactorization(B)
Factor(B::AbstractMatrix)=take_native!(native(B))
check!(f,kind)=nothing # worker installs a symmetric O(1) factory-mode check
function JS.refactorize!(f::Factor{T},B::AbstractMatrix{T}) where T
 candidate=Factor(B);check!(candidate,:refactor)
 typeof(candidate)===typeof(f)||throw(ArgumentError("backend type changed"))
 # Fully constructed/validated candidate before replacing live state.
 for name in fieldnames(typeof(f));setfield!(f,name,getfield(candidate,name));end
 f
end
function JS.copy_basis_factorization(f::Factor{T}) where T
 f.shared_update_count=length(f.updates)
 cloned=from_parts(JS._copy_backend(f.base),JS._copy_upper(f.upper),copy(f.column_order),copy(f.positions),
  copy(f.updates),similar(f.work),similar(f.spike),Vector{Int}[],JS.ForrestTomlinUpdate{T}[],
  f.shared_update_count,JS._copy_sparse_basis_cache(f.sparse),JS._copy_triangular_row_cache(f);enabled=f.joint.enabled)
 cloned.joint.enabled=f.joint.enabled;check!(cloned,:copy);cloned
end
@inline function support!(f,cid)
 if !f.seen[cid];f.seen[cid]=true;push!(f.support,cid);end
 nothing
end
function setvalue!(f,j,row,value)
 col=f.upper[j];slot,_=JS._upper_entry(col,row)
 stored=slot<=length(col.indices)&&col.indices[slot]==row;newstored=!iszero(value)
 JS._set_upper_value_at!(col,row,JS._track_upper_value!(f,value),slot)
 if stored!=newstored
  rid=JS._upper_order(f.upper).order[row];cid=f.column_order[j]
  entries=f.row_columns[rid];p=searchsortedfirst(entries,cid)
  if newstored;insert!(entries,p,cid)
  else;@assert p<=length(entries)&&entries[p]==cid;deleteat!(entries,p);end
 end
 nothing
end
function affected_union!(f,row,first)
 if f.epoch==typemax(Int);fill!(f.marks,0);f.epoch=0;end
 f.epoch+=1;tag=f.epoch;empty!(f.affected)
 for cid in f.row_columns[JS._upper_order(f.upper).order[row]]
  f.positions[cid]<first&&continue;f.marks[cid]=tag;push!(f.affected,cid)
 end
 for cid in f.support
  (f.positions[cid]<first||f.marks[cid]==tag)&&continue
  f.marks[cid]=tag;push!(f.affected,cid)
 end
 f.affected
end
function eliminate!(f::Factor{T},first,last) where T
 indices,multipliers,swapped_rows=JS._take_triangular_update_buffers!(f)
 touched_last=false
 for j in first:last-1
  col=f.upper[j];diagonal=JS._upper_diagonal(col,j)
  swapped=isfinite(f.spike[j])&&isfinite(diagonal)&&abs(f.spike[j])>abs(diagonal)
  if swapped
   push!(swapped_rows,j);affected_union!(f,j,j)
   for cid in f.affected
    trailing=f.positions[cid];old=JS._upper_value(f.upper[trailing],j)
    setvalue!(f,trailing,j,f.spike[trailing]);f.spike[trailing]=old;support!(f,cid)
   end
   touched_last=true;diagonal=JS._upper_diagonal(col,j)
  end
  multiplier=-(f.spike[j]/diagonal)
  iszero(multiplier)&&!swapped&&continue
  push!(indices,j);push!(multipliers,multiplier)
  for cid in f.row_columns[JS._upper_order(f.upper).order[j]]
   trailing=f.positions[cid];trailing<=j&&continue
   value=JS._upper_value(f.upper[trailing],j);iszero(value)&&continue
   updated=f.spike[trailing]+multiplier*value
   f.spike[trailing]=iszero(updated) ? zero(T) : updated
   support!(f,cid);trailing==last&&(touched_last=true)
  end
 end
 touched_last&&setvalue!(f,last,last,f.spike[last])
 indices,multipliers,swapped_rows
end
function native_update_prepared!(f::Factor{T},direction::AbstractVector,pivot_row::Integer,p::Int) where T
 JS._begin_upper_update!(f,p)
 n=length(f.upper);order=JS._upper_order(f.upper);moved=order.order[p];cid=f.column_order[p]
 for rid in f.upper[p].indices.ids
  entries=f.row_columns[rid];slot=searchsortedfirst(entries,cid)
  @assert slot<=length(entries)&&entries[slot]==cid;deleteat!(entries,slot)
 end
 JS._rotate_columns!(f,p)
 for rid in f.upper[n].indices.ids
  entries=f.row_columns[rid];insert!(entries,searchsortedfirst(entries,cid),cid)
 end
 for old in f.support;f.seen[old]=false;end
 empty!(f.support);empty!(f.affected);fill!(f.spike,zero(T))
 append!(f.affected,f.row_columns[moved])
 for colid in f.affected
  j=f.positions[colid];col=f.upper[j];slot,value=JS._upper_entry(col,p)
  @assert slot<=length(col.indices)&&col.indices[slot]==p
  f.spike[j]=value;support!(f,colid)
  if j==n;JS._move_stable_upper_entry!(col,p,n)
  else;setvalue!(f,j,p,zero(T));end
 end
 JS._rotate_upper_order!(order,p,n)
 # Exact source first-spike behavior, including zero/nonfinite diagonal cases.
 first=n
 for j in p:n
  if !iszero(f.spike[j]);first=j;break;end
  if j<n
   diagonal=JS._upper_value(f.upper[j],j)
   if iszero(diagonal)||!isfinite(diagonal);first=j;break;end
  end
 end
 indices,multipliers,swapped=eliminate!(f,first,n)
 push!(f.updates,JS.ForrestTomlinUpdate{T}(p,indices,multipliers,swapped))
 JS._finish_upper_update!(f)
end
function signature(e)
 x=e.args[1];while x.head!=:call;x=x.args[1];end;x
end
contains_family(x)=x in (:ForrestTomlinFactorization,:SuhlSuhlFactorization,:BartelsGolubFactorization) ||
 (x isa Expr && any(contains_family,x.args))
function replace_types(x)
 x===:ComposedRowFactorization&&return :(Main.ChainFT.Factor)
 if x isa Expr
  if x.head===:curly && (x.args[1]===:BartelsGolubFactorization || (x.args[1]===:Union&&contains_family(x)))
   return :(Main.ChainFT.Factor{T})
  end
  return Expr(x.head,map(replace_types,x.args)...)
 end
 x
end
function install_source_methods!()
 selected=Set([:_sync_triangular_rows!,:_apply_dense_row_updates!,:_apply_dense_transposed_row_updates!,
  :_reset_dense_row_cache!,:_invalidate_dense_upper!,:_dense_upper_columns,:_finish_triangular_forward!,
  :_finish_triangular_transpose!,:_transpose_upper_for_rhs!])
 full=Meta.parseall(read(joinpath(dirname(pathof(JS)),"triangular_rows.jl"),String))
 for e in full.args
  e isa Expr && e.head===:function||continue;name=signature(e).args[1];name in selected||continue
  name===:_transpose_upper_for_rhs!&&!occursin("order::UpperRowOrder",string(e.args[1]))&&continue
  x=deepcopy(e);x.args[1]=replace_types(x.args[1]);@assert x.args[2]==e.args[2];Core.eval(JS,x)
 end
 src=Main.definition("triangular_factorization","_take_triangular_update_buffers!");e=Meta.parse(src);old=deepcopy(e)
 e.args[1]=replace_types(e.args[1]);@assert e.args[2]==old.args[2];Core.eval(JS,e)
 @eval JS _row_operation(::Main.ChainFT.Factor)=Val(:add)
 @eval JS begin
  forward_solve!(out::IndexedVector{T},f::Main.ChainFT.Factor{T},rhs::IndexedVector{T};kernel_mode::Symbol=:auto) where T =
   throw(ArgumentError("indexed mode outside dense chain experiment"))
  transpose_solve!(out::IndexedVector{T},f::Main.ChainFT.Factor{T},rhs::IndexedVector{T};kernel_mode::Symbol=:auto) where T =
   throw(ArgumentError("indexed mode outside dense chain experiment"))
 end
end
end
ChainFT.install_source_methods!()
