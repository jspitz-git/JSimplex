module ReuseSlim
const C=Main.ChainFT
const JS=Main.JS
const RV=Main.RowValues
const BR=Main.BtranReuse
const ENABLED=get(ENV,"FT_BTRAN_SLIM","0")=="1"
const AUDIT=BR.AUDIT
const ROW_CERT=get(ENV,"FT_BTRAN_ROW_CERT","0")=="1"
const ACTIVE=Ref(false)
const SAMPLES=Dict{String,Any}[]
const COUNTS=Dict{String,Int}()
const CHECKS=Dict{String,Bool}()
const INSTALLED=Ref(false)
const CERTIFICATE_AST=Ref{Expr}()
@inline note(k,n=1)=AUDIT&&ACTIVE[] ? (COUNTS[k]=get(COUNTS,k,0)+n;nothing) : nothing
reset!()=(empty!(COUNTS);empty!(SAMPLES);ACTIVE[]=true;nothing)
report()=Dict("enabled"=>ENABLED,"audit"=>AUDIT,"counts"=>copy(COUNTS),"source_checks"=>copy(CHECKS),"samples"=>copy(SAMPLES),"row_certificate"=>ROW_CERT&&ENABLED)

# The old factor remains untouched throughout factorization and validation.
# Same-size scratch is only a read-only construction input until adoption below.
function refactor!(f,B)
 if eltype(f.work)===Float64&&Main.FusedBuild.ENABLED
  candidate=Main.FusedBuild.make(B;joint_cache=f.joint)
 else
  candidate=C.take_native!(C.native(B);joint_cache=f.joint)
 end
 C.check!(candidate,:refactor)
 typeof(candidate)===typeof(f)||throw(ArgumentError("backend type changed"))
 c=candidate.joint
 if c===f.joint
  # No array resizing or allocation here. Every numerical consumer initializes
  # its own scratch before reading; a fresh BTRAN must recapture row.
  c.valid=false;c.slot=0;c.age=-1;c.beta=zero(eltype(c.row));c.reason=:unattempted;c.certified_touch=false;empty!(c.indices)
  note("scratch_reused");note("reused_dimension",length(c.row))
 else
  note("scratch_replaced");note("replacement_dimension",length(c.row))
 end
 for name in fieldnames(typeof(f));setfield!(f,name,getfield(candidate,name));end
 f
end

function sample_memory!(kind,f)
 AUDIT&&ACTIVE[]||return nothing
 d=Dict{String,Any}("kind"=>kind,"dimension"=>length(f.work))
 merge!(d,BR.memory(f));push!(SAMPLES,d);nothing
end
function observed_refactor!(f,B)
 sample_memory!("pre_refactor",f)
 result=ENABLED ? refactor!(f,B) : C._slim_saved_refactor!(f,B)
 sample_memory!("post_refactor",f)
 result
end

function row_certificate!(f,d,pivot,k,source,rhs_from_admission=false)
 c=f.joint;T=eltype(c.mu);n=length(source);order=Main.OrderUnbox.required_order(f.upper)
 # Existing stable-CID marks carry union membership; no second numerical vector.
 if f.epoch==typemax(Int);fill!(f.marks,0);f.epoch=0;end
 f.epoch+=1;tag=f.epoch;empty!(f.affected)
 fill!(c.rhs,zero(T));BR.note("mark_clear_elements",n)
 # Ascending source rows preserve the original per-column floating-point order.
 # The leading row initializes stored -0, later exact sums normalize to +0.
 row=RV.row(f.values_cache,f,order.order[k]);isnothing(row)&&return :cache_header
 entries=f.row_columns[order.order[k]];BR.note("union_incidence_entries",length(entries))
 for slot in eachindex(entries)
  cid=entries[slot];j=f.positions[cid];j<=k&&continue
  if f.marks[cid]!=tag;f.marks[cid]=tag;push!(f.affected,cid);end
  c.rhs[j-1]=RV.value(f.values_cache,f,j,k,row,slot);BR.note("certificate_coefficient_reads")
 end
 for i in c.indices
  row=RV.row(f.values_cache,f,order.order[i]);isnothing(row)&&return :cache_header
  entries=f.row_columns[order.order[i]];BR.note("union_incidence_entries",length(entries))
  for slot in eachindex(entries)
   cid=entries[slot];j=f.positions[cid];j<=k&&continue
   if f.marks[cid]!=tag;f.marks[cid]=tag;push!(f.affected,cid);end
   j<=i&&continue # own diagonal is union evidence, never a recurrence term
   a=RV.value(f.values_cache,f,j,i,row,slot);BR.note("certificate_coefficient_reads")
   if !iszero(a)
    updated=c.rhs[j-1]+c.mu[i]*a
    c.rhs[j-1]=iszero(updated) ? zero(T) : updated
    BR.note("certificate_additions")
   end
  end
 end
 BR.note("union_columns",length(f.affected))
 for cid in f.affected
  j=f.positions[cid];acc=c.rhs[j-1];diagonal=JS._upper_diagonal(f.upper[j],j)
  if isfinite(acc)&&isfinite(diagonal)&&abs(acc)>abs(diagonal);return :native_swap;end
  isfinite(acc)&&isfinite(diagonal)&&!iszero(diagonal)||return :native_nonfinite
  multiplier=-(acc/diagonal);BR.note("certificate_divisions")
  (iszero(multiplier)&&iszero(c.mu[j])) || RV.samebits(multiplier,c.mu[j]) || return :multiplier_bits
 end
 beta=iszero(source[k]) ? zero(T) : source[k];touched=false
 for i in c.indices
  a=source[i];iszero(a)&&continue
  updated=beta+c.mu[i]*a
  beta=iszero(updated) ? zero(T) : updated;touched=true
  BR.note("native_pivot_additions")
 end
 isfinite(beta)||return :native_nonfinite
 u=JS._upper_diagonal(f.upper[k],k);expected=u*d[pivot]
 policy=T===Float32 ? C.POLICY32 : C.POLICY64
 bound=policy.pivot_error_tolerance*max(abs(beta),abs(expected))
 JS._pivot_agrees(beta,expected,bound)||return :native_pivot_agreement
 c.rhs[n]=beta;c.beta=beta;c.certified_touch=touched
 :accepted
end

function cached_quality_row!(s,f,x,i,physical_row)
 cache=RV.acquire(f)
 row=isnothing(cache) ? nothing : RV.row(cache,f,physical_row)
 if isnothing(row);return C._slim_original_quality_row!(s,f,x,i,physical_row);end
 entries=f.row_columns[physical_row]
 for slot in eachindex(entries)
  cid=entries[slot];j=f.positions[cid]
  a=RV.value(cache,f,j,i,row,slot)
  JS._compensated_quality_term!(s,a,x[i],j)
 end
 C.tally(:quality_cache_entries,length(entries));C.tally(:sparse_quality_entries,length(entries));C.tally(:sparse_quality_rows)
 nothing
end
function definition(path,name)
 text=read(path,String);m=first(eachmatch(Regex("function "*name*"\\(","m"),text));ex,_=Meta.parse(text,m.offset);ex
end
function install!()
 INSTALLED[]&&return nothing
 # Keep the reference certificate callable for targeted numerical/work probes.
 ex=definition(joinpath(@__DIR__,"btran-exact.jl"),"certificate!");old=deepcopy(ex)
 Main.signature(ex).args[1]=:_slim_saved_certificate!;@assert ex.args[2]==old.args[2];Core.eval(BR,ex)
 CHECKS["original_certificate_body_saved"]=true
 ex=definition(joinpath(@__DIR__,"sparse-quality.jl"),"sparse_row_components!");old=deepcopy(ex)
 Main.signature(ex).args[1]=:_slim_original_quality_row!;@assert ex.args[2]==old.args[2];Core.eval(C,ex)
 CHECKS["original_quality_row_body_saved"]=true
 CHECKS["original_admission_and_quality_enclosure_unchanged"]=all(values(BR.CHECKS))
 # Builder edits are explicit optional scratch inputs, never global pools.
 prior=joinpath(Main.SUITE,"..","ft-btran-update-exact","reproduce")
 chain=read(joinpath(@__DIR__,"chain.jl"),String)
 chain=replace(chain,",joint_cache=nothing"=>"",";joint_cache=nothing"=>"",";joint_cache)"=>")","select_joint(T,n,enabled,joint_cache)"=>"JointCache(T,n,enabled)")
 @assert chain==read(joinpath(prior,"chain.jl"),String)
 builder=read(joinpath(@__DIR__,"fused-build.jl"),String)
 builder=replace(builder,";joint_cache=nothing"=>"",";joint_cache)"=>")","C.select_joint(T,n,Main.BtranReuse.ENABLED,joint_cache)"=>"C.JointCache(T,n,Main.BtranReuse.ENABLED)")
 @assert builder==read(joinpath(prior,"fused-build.jl"),String)
 CHECKS["explicit_owned_scratch_input"]=true
 CHECKS["chain_and_fused_builder_inverse"]=true
 ex=definition(joinpath(@__DIR__,"chain.jl"),"JS.refactorize!");old=deepcopy(ex)
 Main.signature(ex).args[1]=:_slim_saved_refactor!;@assert ex.args[2]==old.args[2];Core.eval(C,ex)
 CHECKS["reference_atomic_refactor_body_saved"]=true
 @eval JS function refactorize!(f::Main.ChainFT.Factor{T},B::AbstractMatrix{T}) where T
  Main.ReuseSlim.observed_refactor!(f,B)
 end
 if ENABLED
  if ROW_CERT
  @eval BR function certificate!(f,d,pivot,k,source,rhs_from_admission=false)
   Main.ReuseSlim.row_certificate!(f,d,pivot,k,source,rhs_from_admission)
  end
  end
  @eval C function sparse_row_components!(s,f,x,i,physical_row)
   Main.ReuseSlim.cached_quality_row!(s,f,x,i,physical_row)
  end
 end
 INSTALLED[]=true;nothing
end
end
