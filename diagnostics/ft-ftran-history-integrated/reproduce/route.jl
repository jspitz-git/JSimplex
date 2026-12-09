include("capture-permutation.jl")
include("grouped-history.jl")

module SparseRoute
using JSimplex,SparseArrays
const JS=JSimplex
const ENABLED=Ref(true);const WORK=get(ENV,"FT_SUPPORT_WORK","1")=="1"
const COUNTS=Dict{String,Int}()
const SOURCE_CHECKS=Dict{String,Bool}()
@inline note(k,n=1)=WORK ? (COUNTS[k]=get(COUNTS,k,0)+n;nothing) : nothing
mutable struct Context
 owner::UInt
 n::Int
 upper::Vector{Bool}
 uq::Vector{Int}
 lower_marks::Vector{Bool}
 lq::Vector{Int}
 lower::Union{Nothing,SparseMatrixCSC{Float64,Int}}
 lower_ok::Bool
 ptr::Vector{Int}
 cols::Vector{Int}
 active::Bool
end
function Context(f)
 n=length(f.work);u=Int[];l=Int[];sizehint!(u,n);sizehint!(l,n)
 Context(objectid(f),n,zeros(Bool,n),u,zeros(Bool,n),l,nothing,false,Int[],Int[],false)
end
const STATES=WeakKeyDict{Any,Context}()
reset!()=empty!(COUNTS)
function context(f)
 c=get(STATES,f,nothing)
 if isnothing(c)||c.n!=length(f.work)||c.owner!=objectid(f)
  c=Context(f);STATES[f]=c;note("contexts")
 end
 c
end
function clear!(marks,queue)
 for i in queue;marks[i]=false;end
 empty!(queue)
end
@inline function mark!(marks,queue,i)
 if !marks[i];marks[i]=true;push!(queue,i);end
end
function invalidate!(f)
 c=get(STATES,f,nothing);isnothing(c)&&return
 c.active=false;c.lower=nothing;c.lower_ok=false
 clear!(c.upper,c.uq);clear!(c.lower_marks,c.lq)
 if c.n!=length(f.work)
  resize!(c.cols,0);delete!(STATES,f)
 else
  # Enforce the NEW L bound immediately, even if every future unit is short.
  e=max(0,nnz(f.base.lower)-c.n)
  c.cols=owned_resize(c.cols,0,index_limit(c.n,e))
 end
 note("invalidations")
end
# Capacity bound uses the current dimension/current L, never unbounded old fill.
function index_limit(n,e)
 m=max(n,e);m>typemax(Int)÷2 ? typemax(Int) : 2m
end
function owned_resize(v::Vector{Int},needed,limit)
 capacity=length(v.ref.mem)
 if capacity<needed || capacity>limit
  grown=capacity+min(max(capacity÷4,32),typemax(Int)-capacity)
  requested=capacity<needed ? min(limit,max(needed,grown)) : needed
  v=Vector{Int}(undef,requested);note("lower_index_allocated_entries",requested)
 end
 resize!(v,needed);v
end
function ensure_lower!(c,b)
 L=b.lower;c.lower===L && return c.lower_ok
 c.lower=L;c.lower_ok=false
 n=c.n;e=max(0,nnz(L)-n);limit=index_limit(n,e)
 c.cols=owned_resize(c.cols,0,limit);note("lower_validation_entries",nnz(L)+n)
 size(L)==(n,n)||return false
 for j in 1:n
  first=L.colptr[j];last=L.colptr[j+1]-1
  first<=last && L.rowval[first]==j && L.nzval[first]==1.0 || return false
  previous=j
  for k in (first+1):last
   row=L.rowval[k];previous<row<=n && isfinite(L.nzval[k]) || return false;previous=row
  end
  isfinite(b.scaling[j])&&b.scaling[j]>0 || return false
 end
 if e==0;c.lower_ok=true;note("identity_lower");return true;end
 p=c.ptr;resize!(p,n+1);fill!(p,0)
 for j in 1:n,k in (L.colptr[j]+1):(L.colptr[j+1]-1);p[L.rowval[k]+1]+=1;end
 p[1]=1;for i in 1:n;p[i+1]+=p[i];end
 c.cols=owned_resize(c.cols,e,limit);cols=c.cols
 # Use row starts as write cursors, then restore starts by shifting ends.
 for j in 1:n,k in (L.colptr[j]+1):(L.colptr[j+1]-1)
  i=L.rowval[k];cols[p[i]]=j;p[i]+=1
 end
 for i in n:-1:2;p[i]=p[i-1];end;p[1]=1
 c.lower_ok=true;note("lower_graph_builds");note("lower_build_entries",2*e+n);note("lower_pointer_restore_entries",n);true
end
function original_upper!(f,rhs,columns,order)
 if WORK
  split=f.row_cache.upper_prefix_safe ? searchsortedfirst(columns,f.positions[rhs.row]) : 1
  note("native_upper_terms",sum(length(f.upper[columns[k]].values)-1 for k in split:length(columns);init=0))
  note("upper_column_divisions",length(columns))
 end
 JS._sr_saved_unit_upper!(f,rhs,columns,order)
end
function original_lower!(destination,b,source)
 if WORK
  note("native_lower_terms",nnz(b.lower)-length(b.work));note("lower_columns_scanned",length(b.work))
  note("lower_copy_and_scale_entries",2length(b.work))
 end
 JS._sr_saved_lower_transpose!(destination,b,source)
end
function original_finish!(destination,f,order,capture_rhs=nothing)
 if WORK
  cache=isnothing(capture_rhs) ? JS._sync_triangular_rows!(f) :
     Main.CapturePermutation.sync!(f,capture_rhs,order)
  note("history_operations_scanned",length(cache.operations));note("history_permutation_entries",length(f.work))
  if f.base isa JS.TrialLowerBackend && isnothing(f.base.fallback)
   note("native_lower_terms",nnz(f.base.lower)-length(f.work));note("lower_columns_scanned",length(f.work));note("lower_copy_and_scale_entries",2length(f.work))
  else
   note("unsupported_lower_work_unobserved")
  end
  destination===f.spike&&note("alias_copy_entries",length(f.work))
 end
 if isnothing(capture_rhs)
  return JS._sr_saved_finish!(destination,f,order)
 end
 JS._sr_captured_finish!(destination,f,order,capture_rhs)
end
function upper!(f,rhs,columns,order)
 if !f.row_cache.upper_prefix_safe || !JS._primal_nearest_rounding(Float64) || get_zero_subnormals()
  note("upper_environment_fallback");return original_upper!(f,rhs,columns,order)
 end
 first=f.positions[rhs.row]
 if length(columns)-searchsortedfirst(columns,first)+1<=32
  note("upper_short_suffix");return original_upper!(f,rhs,columns,order)
 end
 c=context(f);c.active=false;clear!(c.upper,c.uq)
 budget=max(32,c.n÷5);mark!(c.upper,c.uq,order.order[first]);cursor=1;edges=0
 while cursor<=length(c.uq)
  row=c.uq[cursor];cursor+=1
  for cid in f.row_columns[row]
   edges+=1;mark!(c.upper,c.uq,order.order[f.positions[cid]])
   if length(c.uq)>budget
    note("upper_graph_visits",edges);note("upper_dense_fallback")
    return original_upper!(f,rhs,columns,order)
   end
  end
 end
 note("upper_graph_visits",edges);terms=0;processed=0;divisions=0;zerostores=0
 for j in columns
  processed+=1;col=f.upper[j];diagonal=order.order[j];d=JS._upper_diagonal(col,j)
  if !c.upper[diagonal]
   f.work[diagonal]=copysign(0.0,d);zerostores+=1;continue
  end
  value=f.work[diagonal];ids=col.indices.ids
  if !isempty(ids)&&ids[end]==diagonal
   @inbounds for k in 1:(length(ids)-1);value-=col.values[k]*f.work[ids[k]];terms+=1;end
  else
   @inbounds for k in eachindex(ids);ids[k]==diagonal&&continue;value-=col.values[k]*f.work[ids[k]];terms+=1;end
  end
  f.work[diagonal]=value/d;divisions+=1
  if !isfinite(f.work[diagonal])
   note("upper_nonfinite_replay");note("upper_terms",terms);note("upper_columns_scanned",processed);note("upper_column_divisions",divisions);note("upper_signed_zero_stores",zerostores);JS._prepare_transpose_rhs!(f,rhs,order);note("unit_work_initialization_entries",c.n)
   return original_upper!(f,rhs,columns,order)
  end
 end
 c.active=true;note("upper_sparse");note("upper_terms",terms);note("upper_columns_scanned",processed);note("upper_column_divisions",divisions);note("upper_signed_zero_stores",zerostores)
 nothing
end
@inline _already_copied!()=nothing
function prepared_lower!(destination,b,source)
 if WORK
  note("native_lower_terms",nnz(b.lower)-length(b.work));note("lower_columns_scanned",length(b.work))
  note("lower_copy_and_scale_entries",length(b.work))
 end
 JS._sr_prepared_lower!(destination,b,source)
end
function lower!(destination,b,source,c)
 if source===b.work || length(source)!=c.n || length(b.work)!=c.n
  note("lower_input_alias_or_dimension_fallback");return original_lower!(destination,b,source)
 end
 if !ensure_lower!(c,b) || isempty(c.cols)
  note("lower_identity_or_unsupported");return original_lower!(destination,b,source)
 end
 clear!(c.lower_marks,c.lq)
 x=b.work
 # The mandatory input copy also discovers EXACT nonzeros, including subnormals.
 # No tolerance, small-coefficient filter, or extra numerical vector/scan.
 for i in 1:c.n
  value=source[i];x[i]=value
  !iszero(value)&&mark!(c.lower_marks,c.lq,i)
 end
 note("lower_seed_entries",c.n);note("lower_copy_and_scale_entries",c.n)
 note("lower_initial_nonzeros",length(c.lq))
 budget=max(32,c.n÷5);cursor=1;edges=0
 if length(c.lq)>budget
  note("lower_dense_fallback");return prepared_lower!(destination,b,source)
 end
 while cursor<=length(c.lq)
  i=c.lq[cursor];cursor+=1
  for k in c.ptr[i]:(c.ptr[i+1]-1)
   edges+=1;mark!(c.lower_marks,c.lq,c.cols[k])
   if length(c.lq)>budget
    note("lower_graph_visits",edges);note("lower_dense_fallback")
    return prepared_lower!(destination,b,source)
   end
  end
 end
 note("lower_graph_visits",edges)
 L=b.lower;terms=0;signterms=0;processed=0
 for j in c.n:-1:1
  processed+=1
  if c.lower_marks[j]
   value=x[j]
   @inbounds for k in (L.colptr[j]+1):(L.colptr[j+1]-1);value-=L.nzval[k]*x[L.rowval[k]];terms+=1;end
   x[j]=value
   if !isfinite(value)
    note("lower_nonfinite_replay");note("lower_terms",terms);note("zero_sign_terms",signterms);note("lower_columns_scanned",processed)
    # Source was not changed: mandatory replay starts from its original copy.
    return original_lower!(destination,b,source)
   end
  elseif signbit(x[j])
   @inbounds for k in (L.colptr[j]+1):(L.colptr[j+1]-1)
    signterms+=1
    if xor(signbit(L.nzval[k]),signbit(x[L.rowval[k]]));x[j]=0.0;break;end
   end
  end
 end
 for row in 1:c.n
  original=b.row_order[row]
  destination[original]=b.divide_scaling ? x[row]/b.scaling[original] : x[row]*b.scaling[original]
 end
 note("lower_sparse");note("lower_terms",terms);note("zero_sign_terms",signterms);note("lower_columns_scanned",processed);note("lower_copy_and_scale_entries",c.n)
 destination
end
function finish!(destination,f,order,c,capture_rhs=nothing)
 cache=isnothing(capture_rhs) ? JS._sync_triangular_rows!(f) :
       Main.CapturePermutation.sync!(f,capture_rhs,order)
 note("history_permutation_entries",c.n);history_scanned=0
 if isnothing(capture_rhs)
  for row in eachindex(cache.order)
   physical=order.order[row];target=cache.order[row]
   f.spike[target]=f.work[physical]
  end
 else
  Main.CapturePermutation.capture_and_permute!(f,capture_rhs,order,cache)
 end
 if Main.GroupedHistory.use(f.spike)
  groups=Main.GroupedHistory.prepare!(cache)
  rejected=Main.GroupedHistory.replay!(f.spike,cache.operations,groups,Val(true))
  if rejected != 0
   note("history_nonfinite_replay");note("history_operations_scanned",rejected);c.active=false
   return Main.GroupedHistory.original_finish!(destination,f,order)
  end
  history_scanned=length(cache.operations)
 else
  for (target,origin,multiplier) in Iterators.reverse(cache.operations)
   history_scanned+=1
   f.spike[origin]+=multiplier*f.spike[target]
   if !isfinite(f.spike[origin])
    note("history_nonfinite_replay");note("history_operations_scanned",history_scanned);c.active=false
    return original_finish!(destination,f,order)
   end
  end
 end
 note("history_operations_scanned",history_scanned);destination===f.spike&&note("alias_copy_entries",c.n)
 source=destination===f.spike ? copyto!(f.work,f.spike) : f.spike
 lower!(destination,f.base,source,c)
end
function payload(c)
 sum(sizeof(v.ref.mem) for v in (c.uq,c.lq,c.ptr,c.cols))+sizeof(c.upper.ref.mem)+sizeof(c.lower_marks.ref.mem)
end
transpose!(destination,f,rhs)=JS.transpose_solve!(destination,f,rhs)
end
function install_route!()
 # Preserve exact currently installed bodies before introducing route selection.
 ex=deepcopy(INSTALLED_BTRAN_AST);signature(ex).args[1]=:_sr_saved_transpose!;Core.eval(JS,ex)
 Core.eval(JS,CapturePermutation.unit_driver(ex))
 # Select the stable-row overload, then the already installed Factor specialization.
 root=Meta.parseall(read(joinpath(dirname(pathof(JS)),"triangular_rows.jl"),String))
 functions=[e for e in root.args if e isa Expr&&e.head===:function&&signature(e).args[1]===:_transpose_upper_for_rhs!&&occursin("order::UpperRowOrder",string(e.args[1]))]
 ex=deepcopy(only(functions));ex.args[1]=ChainFT.replace_types(ex.args[1]);signature(ex).args[1]=:_sr_saved_unit_upper!;Core.eval(JS,ex)
 text=read(joinpath(K,"direct.jl"),String);start=first(findfirst("function _backend_transpose_solve!",text));_,after=Meta.parse(text,start)
 ex=Meta.parse(text[start:prevind(text,after)]);signature(ex).args[1]=:_sr_saved_lower_transpose!;Core.eval(JS,ex)
 ex=Meta.parse(definition("triangular_rows","_finish_triangular_transpose!"));ex.args[1]=ChainFT.replace_types(ex.args[1]);signature(ex).args[1]=:_sr_saved_finish!;Core.eval(JS,GroupedHistory.dense_finish(ex))
 Core.eval(JS,GroupedHistory.dense_finish(CapturePermutation.dense_finish(ex)))
 GroupedHistory.install_reset!(JS,Meta.parse(definition("triangular_rows","_reset_dense_row_cache!")))
 @eval JS function _transpose_upper_for_rhs!(factor::Main.ChainFT.Factor{Float64},rhs::_UnitTransposeRHS{Float64},columns,order::UpperRowOrder)
  Main.SparseRoute.ENABLED[] ? Main.SparseRoute.upper!(factor,rhs,columns,order) : Main.SparseRoute.original_upper!(factor,rhs,columns,order)
 end
 @eval JS function _finish_triangular_transpose!(destination,factor::Main.ChainFT.Factor{Float64},order::UpperRowOrder,capture_rhs=nothing)
  if Main.SparseRoute.ENABLED[]
   c=get(Main.SparseRoute.STATES,factor,nothing)
   if !isnothing(c) && c.active && c.owner==objectid(factor) && c.n==length(factor.work) && factor.base isa TrialLowerBackend && isnothing(factor.base.diagonal) && isnothing(factor.base.fallback)
    return Main.SparseRoute.finish!(destination,factor,order,c,capture_rhs)
   end
  end
  Main.SparseRoute.original_finish!(destination,factor,order,capture_rhs)
 end
 @eval JS function transpose_solve!(destination::Vector{Float64},factor::Main.ChainFT.Factor{Float64},rhs::_UnitTransposeRHS{Float64})
  try
   Main.SparseRoute.note("unit_work_initialization_entries",length(factor.work))
   _sr_unit_transpose!(destination,factor,rhs)
  finally
   c=get(Main.SparseRoute.STATES,factor,nothing);isnothing(c)||(c.active=false)
  end
 end
 @eval JS function refactorize!(f::Main.ChainFT.Factor{T},B::AbstractMatrix{T}) where T
  old=f.base
  try
   Main.ReuseSlim.observed_refactor!(f,B)
  finally
   f.base!==old && Main.SparseRoute.invalidate!(f)
  end
 end
 nothing
end
install_route!()

# Clone the exact backend, removing ONLY the already completed input copy.
let text=read(joinpath(K,"direct.jl"),String)
 start=first(findfirst("function _backend_transpose_solve!",text));_,after=Meta.parse(text,start)
 original=Meta.parse(text[start:prevind(text,after)]);ex=deepcopy(original);hits=Ref(0)
 function replace_copy(x,from,to)
  if x==from;hits[]+=1;return deepcopy(to);end
  x isa Expr ? Expr(x.head,map(a->replace_copy(a,from,to),x.args)...) : x
 end
 marker=:(Main.SparseRoute._already_copied!())
 ex=replace_copy(ex,:(copyto!(work,rhs)),marker);@assert hits[]==1
 back=deepcopy(ex);hits[]=0;back=replace_copy(back,marker,:(copyto!(work,rhs)))
 @assert hits[]==1&&isequal(back,original)
 signature(ex).args[1]=:_sr_prepared_lower!;Core.eval(JS,ex)
 SparseRoute.SOURCE_CHECKS["prepared_lower_copy_inverse"]=true
end
