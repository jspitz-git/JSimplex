# Experimental native Float64 only. No production source is modified.
module PairFT
using LinearAlgebra,SHA,Serialization
const JS=Main.JS
const ENABLED=get(ENV,"FT_PAIR","0")=="1"
const AUDIT=get(ENV,"FT_PAIR_AUDIT","0")=="1"
const ACTIVE=Ref(false)
const SHARED_ENTRY_ESTIMATE=Ref(0)
const COUNTS=Dict{String,Int}()
const SAMPLES=Dict{String,Any}[]
@inline note(k,n=1)=AUDIT&&ACTIVE[] ? (COUNTS[k]=get(COUNTS,k,0)+n;nothing) : nothing
mutable struct State
 tau::Vector{Float64}
 work::Vector{Float64}
 rho::Vector{Float64} # empty outside audit
 oracle::Vector{Float64} # empty outside audit
 ready::Bool
 factor_id::UInt
 upper_id::UInt
 age::Int
 packed_before::Vector{NTuple{2,VecElement{Float64}}}
 packed_after::Vector{NTuple{2,VecElement{Float64}}}
end
State(n)=State(zeros(n),zeros(n),Float64[],Float64[],false,0,0,-1,
              NTuple{2,VecElement{Float64}}[],NTuple{2,VecElement{Float64}}[])
const STATES=WeakKeyDict{Any,State}()
function raw_single!(out,f,rhs)
 JS._backend_forward_solve!(out,f.base,rhs)
 JS._finish_triangular_forward!(out,f,nothing,length(out))
end
function eligible(ws)
 f=ws.factorization;p=ws.progress.numerical_policy;o=ws.options
 ENABLED && f isa Main.ChainFT.Factor{Float64,JS.TrialLowerBackend} &&
  o.pricing===:steepest_edge && JS._weight_pricing(ws,:dual)===:steepest_edge &&
  o.simplex_strategy===:legacy && p===JS._LEGACY_DUAL_CHECK_POLICY &&
  !o.partial_pricing && isnothing(ws.scratch.hypersparse) &&
  !p.pivot_validation && !p.solve_refinement &&
  isnothing(f.base.fallback) && isnothing(f.base.diagonal) &&
  !Base.mightalias(ws.scratch.row_solution,ws.scratch.rho) &&
  !Base.mightalias(ws.scratch.row_rhs,ws.scratch.rho)
end
function state(ws,stop)
 (eligible(ws)&&JS._readonly_dual_stop(stop))||return nothing
 s=get!(()->State(length(ws.scratch.rho)),STATES,ws)
 @assert length(s.tau)==length(ws.scratch.rho)
 s.ready=false;s
end
# Independent arithmetic streams, shared structural traversal. Original per-RHS
# column/slot/history ordering and explicit-zero arithmetic are preserved.
function kernel!(out::Vector{Float64},s::State,f,a::Vector{Float64},b::Vector{Float64})
 out===f.work && throw(ArgumentError("destination must not alias the factorization work storage"))
 n=JS._check_triangular_dimensions(f,out,a)
 length(b)==n && length(s.tau)==length(s.work)==n || throw(DimensionMismatch("paired RHS dimension"))
 (Base.mightalias(out,b)||Base.mightalias(out,s.tau)||Base.mightalias(s.work,f.work)||
  Base.mightalias(s.tau,a)||Base.mightalias(s.tau,b)) && throw(ArgumentError("paired RHS alias"))
 # Pipeline and ordinary FTRAN both invalidate the destination before begin.
 JS._invalidate_prepared_destination!(f,out)
 source=out===a ? copyto!(f.work,a) : a
 JS._invalidate_prepared_destination!(f,out)
 entry=JS._begin_prepared_spike!(f,out)
 base=f.base;L=base.lower;y=s.tau;v=s.work;work=f.work
 isnothing(base.diagonal)&&isnothing(base.fallback)||error("unsupported paired backend")
 for row in eachindex(out)
  original=base.row_order[row]
  if base.divide_scaling
   out[row]=source[original]/base.scaling[original]
   y[row]=b[original]/base.scaling[original]
  else
   out[row]=source[original]*base.scaling[original]
   y[row]=b[original]*base.scaling[original]
  end
 end
 for column in eachindex(out)
  xvalue=out[column];yvalue=y[column]
  @inbounds for slot in (L.colptr[column]+1):(L.colptr[column+1]-1)
   row=L.rowval[slot];coefficient=L.nzval[slot]
   out[row]-=coefficient*xvalue;y[row]-=coefficient*yvalue
  end
 end
 cache=JS._sync_triangular_rows!(f)
 for (target,origin,multiplier) in cache.operations
  out[target]+=multiplier*out[origin]
  y[target]+=multiplier*y[origin]
 end
 order=isempty(f.upper) ? nothing : f.upper[1].indices.order
 if isnothing(order)
  @assert n==0
 else
  for row in 1:n
   physical=order.order[row];from=cache.order[row]
   work[physical]=out[from];v[physical]=y[from]
  end
  JS._save_prepared_spike!(entry,work,order)
  columns=JS._dense_upper_columns(f)
  for column_index in Iterators.reverse(columns)
   col=f.upper[column_index];diagonal=order.order[column_index]
   d=JS._upper_diagonal(col,column_index)
   xvalue=work[diagonal]/d;yvalue=v[diagonal]/d
   work[diagonal]=xvalue;v[diagonal]=yvalue
   ids=col.indices.ids
   if !isempty(ids)&&ids[end]==diagonal
    @inbounds for slot in 1:length(ids)-1
     row=ids[slot];coefficient=col.values[slot]
     work[row]-=coefficient*xvalue;v[row]-=coefficient*yvalue
    end
   else
    @inbounds for slot in eachindex(ids)
     row=ids[slot];row==diagonal&&continue;coefficient=col.values[slot]
     work[row]-=coefficient*xvalue;v[row]-=coefficient*yvalue
    end
   end
  end
  for column in 1:n
   dest=f.column_order[column];physical=order.order[column]
   out[dest]=work[physical];y[dest]=v[physical]
  end
 end
 JS._finish_prepared_spike!(entry,out)
 s.factor_id=objectid(f);s.upper_id=objectid(f.upper);s.age=length(f.updates)
 AUDIT&&(SHARED_ENTRY_ESTIMATE[]+=nnz_local(L)+sum(length(c.indices) for c in f.upper;init=0))
 out
end
nnz_local(L)=length(L.nzval)
function entering!(ws,column,::Nothing)
 JS._pipeline_basis_solve!(ws.scratch.row_solution,ws,column;prepare_update=true)
end
function entering!(ws,column,s::State)
 JS._pipeline_changed!(ws,ws.scratch.row_solution)
 if AUDIT
  resize!(s.rho,length(ws.scratch.rho));copyto!(s.rho,ws.scratch.rho)
 end
 kernel!(ws.scratch.row_solution,s,ws.factorization,column,ws.scratch.rho)
 note("pairs_computed")
 if AUDIT&&ACTIVE[]&&get(ENV,"FT_PAIR_CAPTURE","0")=="1"&&length(SAMPLES)<20
  # Stratify across iterations, contexts and chain age; sampled in the live
  # solve, independently checked below, serialized factors contain owned arrays.
  target=length(SAMPLES)*1400
  if ws.iterations>=target
   p=joinpath(Main.OUT,"state-"*lpad(string(length(SAMPLES)+1),2,'0')*".bin")
   open(io->serialize(io,(f=ws.factorization,a=copy(column),b=copy(ws.scratch.rho))),p,"w")
   push!(SAMPLES,Dict("path"=>p,"iteration"=>ws.iterations,"dimension"=>length(s.tau),"age"=>length(ws.factorization.updates),"scratch_bytes_plain"=>16length(s.tau)))
  end
 end
 ws.scratch.row_solution
end
function weights!(ws,rho,row,column,entering,pivot,norm,stop,s,refined)
 if !isnothing(s)
  f=ws.factorization
  s.ready=!refined && s.factor_id==objectid(f)&&s.upper_id==objectid(f.upper)&&s.age==length(f.updates)
  if s.ready && AUDIT
   @assert isequal(s.rho,rho) "rho changed before consumption"
   resize!(s.oracle,length(rho));raw_single!(s.oracle,f,rho)
   @assert isequal(s.oracle,s.tau) "paired DSE FTRAN differs"
   note("oracle_equal")
  end
  !s.ready&&note("discarded_after_recovery")
 end
 try
  JS.update_dual_pricing_weights!(ws,rho,row,column,entering,pivot,norm,stop)
 finally
  !isnothing(s)&&(s.ready=false)
 end
end
function take_tau!(ws,rho)
 s=get(STATES,ws,nothing)
 if isnothing(s)||!s.ready
  note("ordinary_dse_fallback")
  return JS._checked_basis_solve!(ws.scratch.tau,ws,rho;operation=:weight_ftran)
 end
 s.ready=false;f=ws.factorization;out=ws.scratch.tau
 # Preserve exactly the original auxiliary FTRAN cache lifecycle, at its
 # original consumption point. No spike payload is published for this RHS.
 JS._invalidate_prepared_destination!(f,out);JS._pipeline_changed!(ws,out)
 JS._invalidate_prepared_destination!(f,out);JS._begin_prepared_spike!(f,out)
 copyto!(out,s.tau);note("pairs_consumed");out
end
function reset!()
 empty!(COUNTS);empty!(SAMPLES);SHARED_ENTRY_ESTIMATE[]=0;ACTIVE[]=true
end
function report()
 Dict("enabled"=>ENABLED,"oracle"=>AUDIT,"counts"=>copy(COUNTS),"samples"=>copy(SAMPLES),
 "live_states"=>length(STATES),"plain_numeric_scratch_bytes"=>sum(16length(s.tau) for s in values(STATES);init=0))
end
end
# Two local substitutions in the ordinary dual iteration and one DSE solve RHS.
# All guards and numerical update bodies are retained and inversely checked.
const PAIR_SOURCE_CHECKS=Dict{String,Bool}()
function install_pair!()
 source=definition("dual_simplex","_dual_iteration_unchecked!")
 replacements=[
 ("    column = _pipeline_column_rhs!(workspace,entering_index)","    paired_state = Main.PairFT.state(workspace,stop_requested)\n    column = _pipeline_column_rhs!(workspace,entering_index)"),
 ("_pipeline_basis_solve!(workspace.scratch.row_solution,workspace,column;prepare_update=true)","Main.PairFT.entering!(workspace,column,paired_state)"),
 ("update_dual_pricing_weights!(workspace, rho, tableau_row, tableau_column,\n                                 entering_index, pivot, dse_weight, stop_requested)","Main.PairFT.weights!(workspace, rho, tableau_row, tableau_column,\n                                 entering_index, pivot, dse_weight, stop_requested,paired_state,refined_row)")]
 original=source
 for (old,new) in replacements
  @assert count(old,source)==1
  source=replace(source,old=>new;count=1)
 end
 restored=source
 for (old,new) in reverse(replacements);restored=replace(restored,new=>old;count=1);end
 @assert restored==original;PAIR_SOURCE_CHECKS["iteration_inverse"]=true
 Core.eval(JS,Meta.parse(source))
 source=definition("dual_simplex","update_dse!");old="_checked_basis_solve!(workspace.scratch.tau,workspace,rho;operation=:weight_ftran)";new="Main.PairFT.take_tau!(workspace,rho)"
 @assert count(old,source)==1;candidate=replace(source,old=>new;count=1)
 @assert replace(candidate,new=>old;count=1)==source
 PAIR_SOURCE_CHECKS["dse_inverse"]=true;Core.eval(JS,Meta.parse(candidate))
end
