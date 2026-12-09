module SparseRoute
using JSimplex,SparseArrays
const JS=JSimplex
const ENABLED=Ref(true);const WORK=get(ENV,"FT_SUPPORT_WORK","1")=="1"
const COUNTS=Dict{String,Int}()
@inline note(k,n=1)=WORK ? (COUNTS[k]=get(COUNTS,k,0)+n;nothing) : nothing
mutable struct Context
 owner::UInt
 n::Int
 upper::BitVector
 uq::Vector{Int}
 lower_marks::BitVector
 lq::Vector{Int}
 lower::Union{Nothing,SparseMatrixCSC{Float64,Int}}
 lower_ok::Bool
 ptr::Vector{Int}
 cols::Vector{Int}
 active::Bool
end
function Context(f)
 n=length(f.work);u=Int[];l=Int[];sizehint!(u,n);sizehint!(l,n)
 Context(objectid(f),n,falses(n),u,falses(n),l,nothing,false,Int[],Int[],false)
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
 c.active=false;c.lower=nothing;c.lower_ok=false;c.ptr=Int[];c.cols=Int[]
 clear!(c.upper,c.uq);clear!(c.lower_marks,c.lq);c.n==length(f.work)||delete!(STATES,f);note("invalidations")
end
function ensure_lower!(c,b)
 L=b.lower;c.lower===L && return c.lower_ok
 c.lower=L;c.lower_ok=false;c.ptr=Int[];c.cols=Int[];note("lower_validation_entries",nnz(L)+c.n)
 n=c.n;size(L)==(n,n)||return false
 for j in 1:n
  first=L.colptr[j];last=L.colptr[j+1]-1
  first<=last && L.rowval[first]==j && L.nzval[first]==1.0 || return false
  previous=j
  for k in (first+1):last
   row=L.rowval[k];previous<row<=n && isfinite(L.nzval[k]) || return false;previous=row
  end
  isfinite(b.scaling[j])&&b.scaling[j]>0 || return false
 end
 if nnz(L)==n;c.lower_ok=true;note("identity_lower");return true;end
 p=zeros(Int,n+1)
 for j in 1:n,k in (L.colptr[j]+1):(L.colptr[j+1]-1);p[L.rowval[k]+1]+=1;end
 p[1]=1;for i in 1:n;p[i+1]+=p[i];end
 cols=Vector{Int}(undef,p[end]-1);cursor=copy(p)
 for j in 1:n,k in (L.colptr[j]+1):(L.colptr[j+1]-1);i=L.rowval[k];cols[cursor[i]]=j;cursor[i]+=1;end
 c.ptr=p;c.cols=cols;c.lower_ok=true;note("lower_graph_builds");note("lower_build_entries",2*(nnz(L)-n)+n);true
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
function original_finish!(destination,f,order)
 if WORK
  note("history_operations_scanned",length(JS._sync_triangular_rows!(f).operations));note("history_permutation_entries",length(f.work))
  if f.base isa JS.TrialLowerBackend && isnothing(f.base.fallback)
   note("native_lower_terms",nnz(f.base.lower)-length(f.work));note("lower_columns_scanned",length(f.work));note("lower_copy_and_scale_entries",2length(f.work))
  else
   note("unsupported_lower_work_unobserved")
  end
  destination===f.spike&&note("alias_copy_entries",length(f.work))
 end
 JS._sr_saved_finish!(destination,f,order)
end
function upper!(f,rhs,columns,order)
 _pc_gate=Main.StageClock.start()
 if !f.row_cache.upper_prefix_safe || !JS._primal_nearest_rounding(Float64) || get_zero_subnormals()
  Main.StageClock.finish!("upper.gate",_pc_gate);note("upper_environment_fallback");return original_upper!(f,rhs,columns,order)
 end
 first=f.positions[rhs.row]
 if length(columns)-searchsortedfirst(columns,first)+1<=32
  Main.StageClock.finish!("upper.gate",_pc_gate);note("upper_short_suffix");return original_upper!(f,rhs,columns,order)
 end
 Main.StageClock.finish!("upper.gate",_pc_gate);_pc_u=Main.StageClock.start()
 c=context(f);c.active=false;clear!(c.upper,c.uq)
 budget=max(32,c.n÷5);mark!(c.upper,c.uq,order.order[first]);cursor=1;edges=0
 while cursor<=length(c.uq)
  row=c.uq[cursor];cursor+=1
  for cid in f.row_columns[row]
   edges+=1;mark!(c.upper,c.uq,order.order[f.positions[cid]])
   if length(c.uq)>budget
    Main.StageClock.finish!("upper.discovery",_pc_u);note("upper_graph_visits",edges);note("upper_dense_fallback")
    return original_upper!(f,rhs,columns,order)
   end
  end
 end
 Main.StageClock.finish!("upper.discovery",_pc_u);_pc_ua=Main.StageClock.start()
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
   Main.StageClock.finish!("upper.arithmetic",_pc_ua);note("upper_nonfinite_replay");note("upper_terms",terms);note("upper_columns_scanned",processed);note("upper_column_divisions",divisions);note("upper_signed_zero_stores",zerostores);JS._prepare_transpose_rhs!(f,rhs,order);note("unit_work_initialization_entries",c.n)
   return original_upper!(f,rhs,columns,order)
  end
 end
 Main.StageClock.finish!("upper.arithmetic",_pc_ua)
 c.active=true;note("upper_sparse");note("upper_terms",terms);note("upper_columns_scanned",processed);note("upper_column_divisions",divisions);note("upper_signed_zero_stores",zerostores)
 nothing
end
function lower!(destination,b,source,c)
 if !ensure_lower!(c,b) || isempty(c.cols)
  note("lower_identity_or_unsupported");return original_lower!(destination,b,source)
 end
 _pc_l=Main.StageClock.start()
 budget=max(32,c.n÷5);cursor=1;edges=0
 while cursor<=length(c.lq)
  i=c.lq[cursor];cursor+=1
  for k in c.ptr[i]:(c.ptr[i+1]-1)
   edges+=1;mark!(c.lower_marks,c.lq,c.cols[k])
   if length(c.lq)>budget
    Main.StageClock.finish!("lower.discovery",_pc_l);note("lower_graph_visits",edges);note("lower_dense_fallback")
    return original_lower!(destination,b,source)
   end
  end
 end
 Main.StageClock.finish!("lower.discovery",_pc_l);_pc_la=Main.StageClock.start()
 note("lower_graph_visits",edges)
 L=b.lower;x=b.work;copyto!(x,source);terms=0;signterms=0;processed=0;note("lower_copy_and_scale_entries",c.n)
 for j in c.n:-1:1
  processed+=1
  if c.lower_marks[j]
   value=x[j]
   @inbounds for k in (L.colptr[j]+1):(L.colptr[j+1]-1);value-=L.nzval[k]*x[L.rowval[k]];terms+=1;end
   x[j]=value
   if !isfinite(value)
    Main.StageClock.finish!("lower.arithmetic_scale",_pc_la);note("lower_nonfinite_replay");note("lower_terms",terms);note("zero_sign_terms",signterms);note("lower_columns_scanned",processed);return original_lower!(destination,b,source)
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
 Main.StageClock.finish!("lower.arithmetic_scale",_pc_la)
 note("lower_sparse");note("lower_terms",terms);note("zero_sign_terms",signterms);note("lower_columns_scanned",processed);note("lower_copy_and_scale_entries",c.n)
 destination
end
function finish!(destination,f,order,c)
 _pc_fp=Main.StageClock.start()
 cache=JS._sync_triangular_rows!(f);note("history_permutation_entries",c.n);note("support_mapping_entries",c.n);clear!(c.lower_marks,c.lq);history_scanned=0
 for row in eachindex(cache.order)
  physical=order.order[row];target=cache.order[row]
  f.spike[target]=f.work[physical]
  c.upper[physical] && mark!(c.lower_marks,c.lq,target)
 end
 Main.StageClock.finish!("finish.permute_support",_pc_fp);_pc_fh=Main.StageClock.start()
 for (target,origin,multiplier) in Iterators.reverse(cache.operations)
  history_scanned+=1
  f.spike[origin]+=multiplier*f.spike[target]
  if !isfinite(f.spike[origin])
   Main.StageClock.finish!("finish.history_support",_pc_fh);note("history_nonfinite_replay");note("history_operations_scanned",history_scanned);c.active=false
   return original_finish!(destination,f,order)
  end
  c.lower_marks[target] && mark!(c.lower_marks,c.lq,origin)
 end
 Main.StageClock.finish!("finish.history_support",_pc_fh)
 note("history_operations_scanned",history_scanned);destination===f.spike&&note("alias_copy_entries",c.n)
 source=destination===f.spike ? copyto!(f.work,f.spike) : f.spike
 lower!(destination,f.base,source,c)
end
function payload(c)
 sum(sizeof(v.ref.mem) for v in (c.uq,c.lq,c.ptr,c.cols))+sizeof(c.upper.chunks.ref.mem)+sizeof(c.lower_marks.chunks.ref.mem)
end
transpose!(destination,f,rhs)=JS.transpose_solve!(destination,f,rhs)
end
function install_route!()
 # Preserve exact currently installed bodies before introducing route selection.
 ex=deepcopy(INSTALLED_BTRAN_AST);signature(ex).args[1]=:_sr_saved_transpose!;Core.eval(JS,ex)
 # Select the stable-row overload, then the already installed Factor specialization.
 root=Meta.parseall(read(joinpath(dirname(pathof(JS)),"triangular_rows.jl"),String))
 functions=[e for e in root.args if e isa Expr&&e.head===:function&&signature(e).args[1]===:_transpose_upper_for_rhs!&&occursin("order::UpperRowOrder",string(e.args[1]))]
 ex=deepcopy(only(functions));ex.args[1]=ChainFT.replace_types(ex.args[1]);signature(ex).args[1]=:_sr_saved_unit_upper!;Core.eval(JS,ex)
 text=read(joinpath(K,"direct.jl"),String);start=first(findfirst("function _backend_transpose_solve!",text));_,after=Meta.parse(text,start)
 ex=Meta.parse(text[start:prevind(text,after)]);signature(ex).args[1]=:_sr_saved_lower_transpose!;Core.eval(JS,ex)
 ex=Meta.parse(definition("triangular_rows","_finish_triangular_transpose!"));ex.args[1]=ChainFT.replace_types(ex.args[1]);signature(ex).args[1]=:_sr_saved_finish!;Core.eval(JS,ex)
 @eval JS function _transpose_upper_for_rhs!(factor::Main.ChainFT.Factor{Float64},rhs::_UnitTransposeRHS{Float64},columns,order::UpperRowOrder)
  Main.SparseRoute.ENABLED[] ? Main.SparseRoute.upper!(factor,rhs,columns,order) : Main.SparseRoute.original_upper!(factor,rhs,columns,order)
 end
 @eval JS function _finish_triangular_transpose!(destination,factor::Main.ChainFT.Factor{Float64},order::UpperRowOrder)
  if Main.SparseRoute.ENABLED[]
   c=get(Main.SparseRoute.STATES,factor,nothing)
   if !isnothing(c) && c.active && c.owner==objectid(factor) && c.n==length(factor.work) && factor.base isa TrialLowerBackend && isnothing(factor.base.diagonal) && isnothing(factor.base.fallback)
    return Main.SparseRoute.finish!(destination,factor,order,c)
   end
  end
  Main.SparseRoute.original_finish!(destination,factor,order)
 end
 @eval JS function transpose_solve!(destination::Vector{Float64},factor::Main.ChainFT.Factor{Float64},rhs::_UnitTransposeRHS{Float64})
  try
   Main.SparseRoute.note("unit_work_initialization_entries",length(factor.work))
   _sr_saved_transpose!(destination,factor,rhs)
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
