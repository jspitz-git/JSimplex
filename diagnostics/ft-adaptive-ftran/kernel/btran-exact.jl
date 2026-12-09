module BtranReuse
const JS=Main.JS
const C=Main.ChainFT
const RV=Main.RowValues
const ENABLED=get(ENV,"FT_BTRAN_EXACT","0")=="1"
const AUDIT=RV.AUDIT
const ACTIVE=Ref(false)
const COMMIT_AST=Ref{Expr}()
const COUNTS=Dict{String,Int}()
const CHECKS=Dict{String,Bool}()
@inline note(k,n=1)=AUDIT&&ACTIVE[] ? (COUNTS[k]=get(COUNTS,k,0)+n;nothing) : nothing
@inline compatible(f)=ENABLED&&f.joint.enabled
@inline _skip_initial_spike!()=nothing
@inline _skip_initial_row_value!()=nothing
mutable struct OracleState{F}
 factor::F
 source_upper::WeakRef
end
const ORACLES=WeakKeyDict{Any,Any}() # diagnostic only; values never retain keys
reset!()=(empty!(COUNTS);empty!(ORACLES);ACTIVE[]=true;nothing)
function payload(c)
 sum(sizeof,(c.row,c.mu,c.rhs,c.indices);init=0)+
 sum(n->sizeof(getfield(c.quality,n)),fieldnames(typeof(c.quality));init=0)
end
report()=Dict("enabled"=>ENABLED,"audit"=>AUDIT,"counts"=>copy(COUNTS),
 "source_checks"=>copy(CHECKS),"audit_oracle_factors"=>length(ORACLES))

function memory(f)
 c=f.joint;arrays=Any[c.row,c.mu,c.rhs,c.indices]
 append!(arrays,[getfield(c.quality,n) for n in fieldnames(typeof(c.quality))])
 cap(v)=length(getfield(v,:ref).mem)*sizeof(eltype(v))
 quality_oracle=0
 if C.AUDIT_WORK
  ref=eltype(f.work)===Float32 ? C.ORACLE32 : C.ORACLE64
  if !isnothing(ref[]);quality_oracle=sum(n->cap(getfield(ref[],n)),fieldnames(typeof(ref[]));init=0);end
 end
 Dict("joint_logical_payload_bytes"=>sum(sizeof,arrays;init=0),"joint_capacity_bytes"=>sum(cap,arrays;init=0),
  "joint_reachable_bytes"=>Base.summarysize(c),"affected_capacity_bytes"=>cap(f.affected),
  "support_capacity_bytes"=>cap(f.support),"audit_quality_oracle_capacity_bytes"=>quality_oracle,
  "new_proof_vector_bytes"=>0)
end

# A union of original leaving-row and nonzero proposed-multiplier rows contains
# every possibly nonzero native recurrence. A proposed nonzero multiplier's own
# diagonal guarantees its column is included, even if the proposal is wrong.
function certificate!(f,d,pivot,k,source,rhs_from_admission=false)
 c=f.joint;T=eltype(c.mu);n=length(source);order=Main.OrderUnbox.required_order(f.upper)
 # Admission initialized rhs to zero except its single logical-k entry.
 if rhs_from_admission;c.rhs[k]=zero(T);note("mark_clear_elements",1)
 else;fill!(c.rhs,zero(T));note("mark_clear_elements",n);end
 empty!(f.affected)
 function union_row(i)
  rid=order.order[i];isnothing(RV.row(f.values_cache,f,rid))&&return false
  entries=f.row_columns[rid]
  note("union_incidence_entries",length(entries))
  for cid in entries
   f.positions[cid]<=k&&continue
   if iszero(c.rhs[cid]);c.rhs[cid]=one(T);push!(f.affected,cid);end
  end
  true
 end
 union_row(k)||return :cache_header
 for i in c.indices;union_row(i)||return :cache_header;end
 note("union_columns",length(f.affected))
 # Marks are no longer needed. The same owned vector now holds the native
 # final spike, indexed by post-rotation logical column, including untouched0.
 fill!(c.rhs,zero(T))
 for cid in f.affected
  j=f.positions[cid];col=f.upper[j];acc=zero(T)
  first=searchsortedfirst(col.indices,k)
  for slot in first:length(col.indices)
   i=order.positions[col.indices.ids[slot]];i>=j&&break
   a=col.values[slot];note("certificate_coefficient_reads")
   if i==k
    acc=a # stored signed zero is part of the original initial row spike
   elseif !iszero(c.mu[i])&&!iszero(a)
    updated=acc+c.mu[i]*a
    acc=iszero(updated) ? zero(T) : updated
    note("certificate_additions")
   end
  end
  diagonal=JS._upper_diagonal(col,j)
  # Exactly the original swap predicate; a true native swap always falls back.
  if isfinite(acc)&&isfinite(diagonal)&&abs(acc)>abs(diagonal)
   return :native_swap
  end
  isfinite(acc)&&isfinite(diagonal)&&!iszero(diagonal)||return :native_nonfinite
  multiplier=-(acc/diagonal);note("certificate_divisions")
  (iszero(multiplier)&&iszero(c.mu[j])) || RV.samebits(multiplier,c.mu[j]) || return :multiplier_bits
  c.rhs[j-1]=acc
 end
 beta=iszero(source[k]) ? zero(T) : source[k];touched=false
 for i in c.indices
  a=source[i];iszero(a)&&continue
  updated=beta+c.mu[i]*a
  beta=iszero(updated) ? zero(T) : updated;touched=true
  note("native_pivot_additions")
 end
 isfinite(beta)||return :native_nonfinite
 u=JS._upper_diagonal(f.upper[k],k);expected=u*d[pivot]
 policy=T===Float32 ? C.POLICY32 : C.POLICY64
 bound=policy.pivot_error_tolerance*max(abs(beta),abs(expected))
 JS._pivot_agrees(beta,expected,bound)||return :native_pivot_agreement
 c.rhs[n]=beta;c.beta=beta;c.certified_touch=touched
 :accepted
end
function admit!(f,d,pivot,k,source,cache)
 c=f.joint;c.certified_touch=false
 ENABLED&&c.enabled||return :disabled
 !isnothing(cache)&&Main.SpikeDirect.supported(f,d,cache)||return :cache
 note("admission_attempts")
 reason=C._exact_original_admission!(f,d,pivot,k,source)
 if reason===:accepted
  note("quality_accepted")
  reason=certificate!(f,d,pivot,k,source,true)
 end
 if AUDIT&&ACTIVE[];note("reason_"*string(reason));end
 reason
end

function quiet_oracle(fn)
 reads=RV.READS[];fallbacks=RV.FALLBACK_ROWS[];samples=length(RV.SAMPLES)
 invalid=copy(RV.INVALIDATIONS);work=copy(C.COUNTS)
 try;fn()
 finally
  RV.READS[]=reads;RV.FALLBACK_ROWS[]=fallbacks;resize!(RV.SAMPLES,samples)
  empty!(RV.INVALIDATIONS);merge!(RV.INVALIDATIONS,invalid)
  empty!(C.COUNTS);merge!(C.COUNTS,work)
 end
end
function oracle_before!(f,d,pivot,k,source)
 AUDIT&&ACTIVE[]||return nothing
 quiet_oracle() do
  state=get(ORACLES,f,nothing)
  if isnothing(state)||state.source_upper.value!==f.upper||length(state.factor.updates)!=length(f.updates)
   oracle=C.from_parts(JS._copy_backend(f.base),deepcopy(f.upper),copy(f.column_order),copy(f.positions),
    deepcopy(f.updates),similar(f.work),similar(f.spike),Vector{Int}[],JS.ForrestTomlinUpdate{eltype(f.work)}[],
    0,nothing,JS._copy_triangular_row_cache(f);enabled=false)
   oracle.row_cache.upper_prefix_safe=f.row_cache.upper_prefix_safe
   state=OracleState(oracle,WeakRef(f.upper));ORACLES[f]=state;note("oracle_initializations")
  end
  oracle=state.factor;cache=RV.acquire(oracle);@assert !isnothing(cache)
  C.direct_cached_native_update!(cache,oracle,d,pivot,k,source)
  cache.age=length(oracle.updates)
  state
 end
end
function canonical_equal!(a,b)
 @assert a.column_order==b.column_order&&a.positions==b.positions
 @assert length(a.upper)==length(b.upper)&&a.row_columns==b.row_columns
 for j in eachindex(a.upper)
  x=a.upper[j];y=b.upper[j]
  @assert x.indices.ids==y.indices.ids&&length(x.values)==length(y.values)
  @assert all(RV.samebits(x.values[i],y.values[i]) for i in eachindex(x.values))
 end
 if !isempty(a.upper)
  @assert a.upper[1].indices.order.order==b.upper[1].indices.order.order
  @assert a.upper[1].indices.order.positions==b.upper[1].indices.order.positions
 end
 @assert RV.exact(b)
 if !a.values_cache.valid;note("oracle_invalid_cache_states");return nothing;end
 @assert RV.exact(a)
 @assert all(length(x)==length(y)&&all(RV.samebits(x[i],y[i]) for i in eachindex(x)) for (x,y) in zip(a.values_cache.values,b.values_cache.values))
 note("oracle_canonical_checks")
 nothing
end
function after!(f,state,reason)
 AUDIT&&ACTIVE[]||return nothing
 g=state.factor;a=last(f.updates);b=last(g.updates)
 @assert a.pivot==b.pivot
 @assert a.indices==b.indices&&a.swapped_rows==b.swapped_rows&&length(a.multipliers)==length(b.multipliers)
 @assert all(RV.samebits(a.multipliers[i],b.multipliers[i]) for i in eachindex(a.multipliers))
 @assert all(RV.samebits(f.spike[i],g.spike[i]) for i in eachindex(f.spike))
 @assert f.row_cache.upper_prefix_safe==g.row_cache.upper_prefix_safe
 note("oracle_update_equal");reason===:accepted&&note("oracle_reuse_equal")
 if length(f.updates)%80==0||length(f.updates)==1
  quiet_oracle(()->canonical_equal!(f,g))
 end
 nothing
end
function finish!(f)
 AUDIT&&ACTIVE[]||return nothing
 state=get(ORACLES,f,nothing)
 if !isnothing(state)&&state.source_upper.value===f.upper
  quiet_oracle(()->canonical_equal!(f,state.factor))
 end
 nothing
end

function rewrite(x,a,b,hits=Ref(0))
 if x==a;hits[]+=1;return deepcopy(b);end
 x isa Expr ? Expr(x.head,map(y->rewrite(y,a,b,hits),x.args)...) : x
end
function install!()
 C.ENABLED[]=ENABLED
 # Exact original admission, changing only where the prepared spike is read.
 text=read(joinpath(@__DIR__,"joint.jl"),String);start=first(findfirst("function eligibility!",text));_,after=Meta.parse(text,start)
 original=Meta.parse(text[start:prevind(text,after)]);ex=deepcopy(original)
 Main.signature(ex).args[1]=:_exact_original_admission!;push!(Main.signature(ex).args,:prepared_source)
 hits=Ref(0);ex=rewrite(ex,:(f.spike),:prepared_source,hits);@assert hits[]==3
 back=rewrite(deepcopy(ex),:prepared_source,:(f.spike));pop!(Main.signature(back).args);Main.signature(back).args[1]=:eligibility!
 @assert isequal(back,original);Core.eval(C,ex);CHECKS["original_admission_inverse"]=true
 # Original capture body then scalar work observations; no extra basis solve.
 start=first(findfirst("function capture!",text));_,after=Meta.parse(text,start);ex=Meta.parse(text[start:prevind(text,after)])
 old=deepcopy(ex);Main.signature(ex).args[1]=:_exact_saved_capture!;@assert ex.args[2]==old.args[2];Core.eval(C,ex)
 @eval C function capture!(f,rhs,order)
  _exact_saved_capture!(f,rhs,order)
  if Main.BtranReuse.AUDIT&&Main.BtranReuse.ACTIVE[]&&f.joint.valid
   Main.BtranReuse.note("captures");Main.BtranReuse.note("captured_elements",length(f.joint.row))
  end
  nothing
 end
 CHECKS["original_capture_body"]=true
 # Clone the actual installed borrowed-spike native kernel. All prefix/cache
 # mutation and tail code is kept; certified elimination/history is the middle.
 original=deepcopy(Main.SPIKE_NATIVE[]);ex=deepcopy(original);Main.signature(ex).args[1]=:cached_exact_joint!
 fill_old=:(fill!(f.spike,zero(T)));fill_new=:(Main.BtranReuse._skip_initial_spike!())
 row_old=:(f.spike[j]=value);row_new=:(Main.BtranReuse._skip_initial_row_value!())
 hits=Ref(0);ex=rewrite(ex,fill_old,fill_new,hits);@assert hits[]==1
 hits=Ref(0);ex=rewrite(ex,row_old,row_new,hits);@assert hits[]==1
 args=ex.args[2].args;region_first=findfirst(x->x==:(first=n),args)
 region_last=findfirst(x->x isa Expr&&x.head===:(=)&&x.args[2] isa Expr&&x.args[2].head===:call&&x.args[2].args[1]===:cached_eliminate!,args)
 @assert !isnothing(region_first)&&!isnothing(region_last)&&region_first<region_last
 removed=deepcopy(args[region_first:region_last]);prefix=deepcopy(args[1:region_first-1]);tail=deepcopy(args[region_last+1:end])
 middle=quote
  copyto!(f.spike,f.joint.rhs)
  indices,multipliers,swapped=JS._take_triangular_update_buffers!(f)
  for i in f.joint.indices;push!(indices,i-1);push!(multipliers,f.joint.mu[i]);end
  if f.joint.certified_touch;cached_setvalue!(cache,f,n,n,f.joint.beta);end
 end
 ex.args[2].args=vcat(prefix,middle.args,tail)
 back=deepcopy(ex);back.args[2].args=vcat(prefix,removed,tail)
 back=rewrite(rewrite(back,fill_new,fill_old),row_new,row_old);Main.signature(back).args[1]=Main.signature(original).args[1]
 @assert isequal(back,original);COMMIT_AST[]=deepcopy(ex);Core.eval(C,ex);CHECKS["native_commit_prefix_tail_inverse"]=true
 # Only exact certified mode can bypass elimination; rejection retains the
 # installed current native path and its valid coefficient cache.
 original=deepcopy(Main.SPIKE_ROOT[]);ex=deepcopy(original)
 a=:(reason=f.joint.enabled ? eligibility!(f,d,p,k) : :disabled)
 b=quote
  oracle=Main.BtranReuse.oracle_before!(f,d,p,k,prepared_source)
  reason=Main.BtranReuse.admit!(f,d,p,k,prepared_source,cache)
 end
 hits=Ref(0);ex=rewrite(ex,a,b,hits);@assert hits[]==1
 invalid_old=:(Main.RowValues.invalidate!(f,:joint));invalid_new=:(nothing)
 hits=Ref(0);ex=rewrite(ex,invalid_old,invalid_new,hits);@assert hits[]==1
 call_old=:(joint_update!(f,k));call_new=:(cached_exact_joint!(cache,f,d,p,k,prepared_source))
 hits=Ref(0);ex=rewrite(ex,call_old,call_new,hits);@assert hits[]==1
 # Insert post-return oracle after native/current root has updated cache age.
 block=ex.args[2];catch_expr=only(filter(x->x isa Expr&&x.head===:try,block.args))
 normal=catch_expr.args[1];idx=findlast(x->x===:result,normal.args);@assert !isnothing(idx)
 insert!(normal.args,idx,:(Main.BtranReuse.after!(f,oracle,reason)))
 # Inverse all edits without replacing unrelated original `nothing` nodes.
 back=deepcopy(ex);tb=only(filter(x->x isa Expr&&x.head===:try,back.args[2].args)).args[1]
 deleteat!(tb.args,findfirst(x->x==:(Main.BtranReuse.after!(f,oracle,reason)),tb.args))
 back=rewrite(rewrite(back,b,a),call_new,call_old)
 # Restore the known first expression in the accepted branch only.
 function restore_accepted(x)
  x isa Expr||return x
  if x.head===:if&&x.args[1]==:(reason===:accepted)
   body=x.args[2];where=findfirst(y->y==:(nothing),body.args);@assert !isnothing(where);body.args[where]=invalid_old
   return x
  end
  Expr(x.head,map(restore_accepted,x.args)...)
 end
 back=restore_accepted(back);@assert isequal(back,original)
 Core.eval(C,ex);CHECKS["root_original_native_fallback_inverse"]=true
 nothing
end
end
