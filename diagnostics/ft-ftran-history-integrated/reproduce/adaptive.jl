include("stages.jl")
module AdaptiveFtran
using SparseArrays
const JS=Main.JS
const A=Main.AdaptiveStages
const ENABLED=get(ENV,"FT_ADAPT","0")=="1"
const AUDIT=get(ENV,"FT_ADAPT_AUDIT","0")=="1"
const COUNTS=Dict{String,Int}()
const SOURCE_CHECKS=Dict{String,Bool}()
@inline note(k,n=1)=A.WORK ? (COUNTS[k]=get(COUNTS,k,0)+n;nothing) : nothing
mutable struct Proof
 colptr::WeakRef
 rowval::WeakRef
 nzval::WeakRef
 token::NTuple{6,Int}
 ok::Bool
end
@inline proof_token(L,n)=(n,size(L,1),size(L,2),length(L.colptr),length(L.rowval),length(L.nzval))
@inline proof_matches(p,L,n)=p.colptr.value===L.colptr&&p.rowval.value===L.rowval&&p.nzval.value===L.nzval&&p.token==proof_token(L,n)
const PROOFS=WeakKeyDict{Any,Proof}()
const ORACLES=WeakKeyDict{Any,Tuple{Vector{Float64},Vector{Float64}}}()
@inline environment()=JS._primal_nearest_rounding(Float64)&&!get_zero_subnormals()
@inline seed_safe(v)=isfinite(v)&&!(iszero(v)&&signbit(v))
@inline sparse(safe,count,n)=safe&&count<=max(1,n÷5)
invalidate!(f)=(delete!(PROOFS,f);nothing)
function lower_ok(f)
 L=f.base.lower;n=length(f.work);p=get(PROOFS,f,nothing)
 if !isnothing(p)&&proof_matches(p,L,n);return p.ok;end
 ok=size(L)==(n,n)
 if ok
  for j in 1:n
   start=L.colptr[j];stop=L.colptr[j+1]-1
   if !(start<=stop&&L.rowval[start]==j&&L.nzval[start]==1.0);ok=false;break;end
   previous=j
   for k in start+1:stop
    i=L.rowval[k]
    if !(previous<i<=n&&isfinite(L.nzval[k]));ok=false;break;end
    previous=i
   end
   ok||break
  end
 end
 PROOFS[f]=Proof(WeakRef(L.colptr),WeakRef(L.rowval),WeakRef(L.nzval),proof_token(L,n),ok);note("lower_proof_builds");note("lower_proof_entries",length(L.nzval));ok
end
function scratch(f,x,y)
 o=get(ORACLES,f,nothing);n=length(x)
 if isnothing(o)||length(o[1])!=n;o=(zeros(n),zeros(n));ORACLES[f]=o;end
 copyto!(o[1],x);!isnothing(y)&&copyto!(o[2],y);o
end
function lower!(x,y,f,sx,sy=false)
 before=AUDIT ? scratch(f,x,y) : nothing
 if isnothing(y);A.lower_single!(x,f.base.lower,sx)
 else;A.lower_pair!(x,y,f.base.lower,sx,sy);end
 note("lower_single_calls",isnothing(y) ? 1 : 0);note("lower_pair_calls",isnothing(y) ? 0 : 1)
 note("lower_sparse_rhs",Int(sx)+(isnothing(y) ? 0 : Int(sy)))
 if AUDIT
  L=f.base.lower
  for j in eachindex(x)
   a=before[1][j];b=isnothing(y) ? 0.0 : before[2][j]
   @inbounds for k in L.colptr[j]+1:L.colptr[j+1]-1
    i=L.rowval[k];c=L.nzval[k];before[1][i]-=c*a
    if !isnothing(y);before[2][i]-=c*b;end
   end
  end
  @assert isequal(x,before[1]) "adaptive lower differs from original"
  !isnothing(y)&&(@assert isequal(y,before[2]) "adaptive second lower differs")
  COUNTS["lower_exact_rhs"]=get(COUNTS,"lower_exact_rhs",0)+(isnothing(y) ? 1 : 2)
 end
 x
end
function upper!(x,y,f,columns,order,sx,sy=false)
 before=AUDIT ? scratch(f,x,y) : nothing
 if isnothing(y);A.upper_single!(x,f.upper,columns,order,sx)
 else;A.upper_pair!(x,y,f.upper,columns,order,sx,sy);end
 note("upper_single_calls",isnothing(y) ? 1 : 0);note("upper_pair_calls",isnothing(y) ? 0 : 1)
 note("upper_sparse_rhs",Int(sx)+(isnothing(y) ? 0 : Int(sy)))
 if AUDIT
  JS._stable_upper_backsolve_physical!(before[1],f.upper,columns,order)
  @assert isequal(x,before[1]) "adaptive upper differs from original"
  if !isnothing(y)
   JS._stable_upper_backsolve_physical!(before[2],f.upper,columns,order)
   @assert isequal(y,before[2]) "adaptive second upper differs"
  end
  COUNTS["upper_exact_rhs"]=get(COUNTS,"upper_exact_rhs",0)+(isnothing(y) ? 1 : 2)
 end
 x
end
function lower_forward!(out,f,source)
 b=f.base
 if !ENABLED||!environment()||!isnothing(b.fallback)||!isnothing(b.diagonal)||Base.mightalias(out,source)||!lower_ok(f)
  note("lower_native_fallback");return JS._backend_forward_solve!(out,b,source)
 end
 good=true;count=0
 for row in eachindex(out)
  i=b.row_order[row];v=b.divide_scaling ? source[i]/b.scaling[i] : source[i]*b.scaling[i]
  out[row]=v;good &= seed_safe(v);count+=!iszero(v)
 end
 lower!(out,nothing,f,sparse(good,count,length(out)))
end
function reset!()
 empty!(COUNTS);empty!(A.COUNTS);nothing
end
function report()
 Dict("enabled"=>ENABLED,"audit"=>AUDIT,"work_instrumented"=>A.WORK,"counts"=>copy(COUNTS),"stage_counts"=>copy(A.COUNTS),
 "source_checks"=>copy(SOURCE_CHECKS),"plain_numeric_scratch_bytes"=>0,"proof_contexts_alive"=>length(PROOFS),
 "proofs_hold_only_weak_lower"=>true,"audit_scratch_bytes"=>sum(sizeof(o[1])+sizeof(o[2]) for o in values(ORACLES);init=0),"density_threshold"=>"1/5 performance only")
end
end

function af_edit(s,old,new,label)
 @assert count(old,s)==1 label
 out=replace(s,old=>new;count=1);@assert replace(out,new=>old;count=1)==s label
 AdaptiveFtran.SOURCE_CHECKS[label]=true;out
end
function af_save(source,newname,mod)
 ex=Meta.parse(source);signature(ex).args[1]=newname;Core.eval(mod,ex)
end
function install_adaptive!()
 # Specific dispatch preserves generic Float32/BigFloat/backend paths.
 root=Meta.parseall(read(joinpath(dirname(pathof(JS)),"triangular_factorization.jl"),String))
 original=only(e for e in root.args if e isa Expr&&e.head===:function&&occursin("function _triangular_forward_solve!",string(e))&&occursin("rhs::StridedVector",string(e.args[1])))
 s=string(original)
 s=replace(s,"factor::AbstractTriangularBasisFactorization{T}"=>"factor::Main.ChainFT.Factor{T,TrialLowerBackend}")
 saved=replace(s,"_finish_triangular_forward!(destination, factor, prepared, n)"=>"_af_saved_finish!(destination, factor, prepared, n)")
 af_save(saved,:_af_saved_forward!,JS)
 s=af_edit(s,"_backend_forward_solve!(destination, factor.base, source)","Main.AdaptiveFtran.lower_forward!(destination,factor,source)","single_lower_call_only")
 Core.eval(JS,Meta.parse(s))
 # Clone original composed-row finish, change only the existing permutation
 # loop to collect flags and its following U call to use the adaptive stage.
 text=read(joinpath(dirname(pathof(JS)),"triangular_rows.jl"),String)
 start=first(findfirst("function _finish_triangular_forward!",text));ex,after=Meta.parse(text,start);s=text[start:prevind(text,after)]
 s=replace(s,"factor::ComposedRowFactorization"=>"factor::Main.ChainFT.Factor{Float64,TrialLowerBackend}")
 af_save(s,:_af_saved_finish!,JS)
 # Use the same group boundaries as BTRAN in the native add path.
 old="    for (target, source, multiplier) in cache.operations\n        _compiled_row_operation!(destination, target, source, multiplier, operation)\n    end"
 grouped="    if operation === Val(:add) && destination isa Vector{Float64}\n        Main.GroupedHistory.replay_forward!(destination, cache)\n    else\n        for (target, source, multiplier) in cache.operations\n            _compiled_row_operation!(destination, target, source, multiplier, operation)\n        end\n    end"
 s=af_edit(s,old,grouped,"single_history_grouped")
 s=af_edit(s,"    cache = _sync_triangular_rows!(factor)","    Main.AdaptiveFtran.ENABLED || return _af_saved_finish!(destination,factor,prepared,n)\n    cache = _sync_triangular_rows!(factor)","finish_dispatch")
 s=af_edit(s,"        for row in 1:n\n            factor.work[order.order[row]] = destination[cache.order[row]]\n        end", "        af_good=true;af_count=0\n        for row in 1:n\n            af_v=destination[cache.order[row]]\n            factor.work[order.order[row]]=af_v\n            af_good &= Main.AdaptiveFtran.seed_safe(af_v);af_count+=!iszero(af_v)\n        end", "finish_seed_during_existing_copy")
 s=af_edit(s,"        _stable_upper_backsolve_physical!(factor.work, factor.upper,\n                                         _dense_upper_columns(factor), order)","        af_columns=_dense_upper_columns(factor)\n        af_safe=Main.AdaptiveFtran.environment()&&factor.row_cache.upper_prefix_safe&&Main.AdaptiveFtran.sparse(af_good,af_count,n)\n        Main.AdaptiveFtran.upper!(factor.work,nothing,factor,af_columns,order,af_safe)","single_upper_stage_only")
 Core.eval(JS,Meta.parse(s))
 # Paired body: keep cache lifecycle, history order, prepared spike and final
 # permutation at the original sites. Only L/U coefficient loops change.
 s=read(joinpath(K,"pair.jl"),String);start=first(findfirst("function kernel!",s));_,after=Meta.parse(s,start);s=s[start:prevind(s,after)]
 af_save(s,:_af_saved_kernel!,PairFT)
 s=af_edit(s," out===f.work", " Main.AdaptiveFtran.ENABLED || return _af_saved_kernel!(out,s,f,a,b)\n out===f.work","pair_dispatch")
 s=af_edit(s," for row in eachindex(out)\n  original=base.row_order[row]", " af_x_good=true;af_y_good=true;af_x_count=0;af_y_count=0\n for row in eachindex(out)\n  original=base.row_order[row]", "pair_seed_init")
 s=af_edit(s,"   y[row]=b[original]*base.scaling[original]\n  end\n end", "   y[row]=b[original]*base.scaling[original]\n  end\n  af_x_good &= Main.AdaptiveFtran.seed_safe(out[row]);af_y_good &= Main.AdaptiveFtran.seed_safe(y[row])\n  af_x_count+=!iszero(out[row]);af_y_count+=!iszero(y[row])\n end", "pair_seed_existing_scaling")
 old=" for column in eachindex(out)\n  xvalue=out[column];yvalue=y[column]\n  @inbounds for slot in (L.colptr[column]+1):(L.colptr[column+1]-1)\n   row=L.rowval[slot];coefficient=L.nzval[slot]\n   out[row]-=coefficient*xvalue;y[row]-=coefficient*yvalue\n  end\n end"
 new=" af_lower_ok=Main.AdaptiveFtran.environment()&&Main.AdaptiveFtran.lower_ok(f)\n Main.AdaptiveFtran.lower!(out,y,f,af_lower_ok&&Main.AdaptiveFtran.sparse(af_x_good,af_x_count,n),af_lower_ok&&Main.AdaptiveFtran.sparse(af_y_good,af_y_count,n))"
 s=af_edit(s,old,new,"pair_lower_stage_only")
 old="  for row in 1:n\n   physical=order.order[row];from=cache.order[row]\n   work[physical]=out[from];v[physical]=y[from]\n  end"
 new="  af_x_good=true;af_y_good=true;af_x_count=0;af_y_count=0\n  for row in 1:n\n   physical=order.order[row];from=cache.order[row]\n   af_x=out[from];af_y=y[from];work[physical]=af_x;v[physical]=af_y\n   af_x_good &= Main.AdaptiveFtran.seed_safe(af_x);af_y_good &= Main.AdaptiveFtran.seed_safe(af_y)\n   af_x_count+=!iszero(af_x);af_y_count+=!iszero(af_y)\n  end"
 s=af_edit(s,old,new,"pair_upper_seed_existing_copy")
 start=first(findfirst("  for column_index in Iterators.reverse(columns)",s));stop=first(findnext("  for column in 1:n",s,start));old=s[start:prevind(s,stop)]
 new="  af_upper_ok=Main.AdaptiveFtran.environment()&&f.row_cache.upper_prefix_safe\n  Main.AdaptiveFtran.upper!(work,v,f,columns,order,af_upper_ok&&Main.AdaptiveFtran.sparse(af_x_good,af_x_count,n),af_upper_ok&&Main.AdaptiveFtran.sparse(af_y_good,af_y_count,n))\n"
 s=af_edit(s,old,new,"pair_upper_stage_only")
 af_save(s,:_packed_reference_kernel!,PairFT)
 Core.eval(PairFT,Meta.parse(s))
end
install_adaptive!()
