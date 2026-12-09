module FusedBuild
using LinearAlgebra,SparseArrays
const JS=Main.JS
const C=Main.ChainFT
const RV=Main.RowValues
const ENABLED=get(ENV,"FT_FUSED_BUILD","0")=="1"
const AUDIT=RV.AUDIT
const ACTIVE=Ref(false)
const COUNTS=Dict{String,Int}()
const SAMPLES=Vector{Dict{String,Any}}()
const SOURCE_CHECKS=Dict{String,Bool}()
note(k,n=1)=AUDIT&&ACTIVE[] ? (COUNTS[k]=get(COUNTS,k,0)+n;nothing) : nothing
reset!()=(empty!(COUNTS);empty!(SAMPLES);ACTIVE[]=true;nothing)
report()=Dict("enabled"=>ENABLED,"audit"=>AUDIT,"counts"=>copy(COUNTS),"samples"=>copy(SAMPLES),
 "new_retained_numeric_bytes"=>0)

# Reuse an already factorized backend on unsupported native paths. The whole
# original FT constructor is cloned, changing only the source of its backend.
function install_backend_constructor!()
 original=Main.original_expression("triangular_factorization",:ForrestTomlinFactorization,
  ex->occursin("policy::_NativePivotPolicy",string(ex.args[1])) && ex.head===:function)
 candidate=deepcopy(original);sig=Main.signature(candidate)
 sig.args[1]=:_fr_existing_backend;push!(sig.args,:existing_backend)
 old=:(base = _factorize_basis(B,Val(R),policy));new=:(base = existing_backend);hits=Ref(0)
 function rewrite(x,a,b)
  x==a && (hits[]+=1;return deepcopy(b))
  x isa Expr ? Expr(x.head,map(y->rewrite(y,a,b),x.args)...) : x
 end
 candidate=rewrite(candidate,old,new);@assert hits[]==1
 back=rewrite(deepcopy(candidate),new,old)
 pop!(Main.signature(back).args);Main.signature(back).args[1]=:ForrestTomlinFactorization
 @assert isequal(back,original)
 Core.eval(JS,candidate);SOURCE_CHECKS["existing_backend_constructor_inverse"]=true
 # These exact predicates remain shared with the original direct constructor.
 source=read(joinpath(@__DIR__,"direct.jl"),String)
 @assert occursin("divide=_umfpack_scale_mode(F,L,U,p,q,scaling)",source)
 @assert occursin("L.rowval[L.colptr[i]]==i && L.nzval[L.colptr[i]]==1.0,1:n)",source)
 SOURCE_CHECKS["original_scaling_helper_and_unit_lower_predicate"]=true
 original_index=Main.chain_definition("build_index!")
 @assert occursin("prev<row<=j||throw(ArgumentError(\"noncanonical input upper\"))",original_index)
 @assert occursin("d=JS._upper_diagonal(col,j);finite &= isfinite(d)&&!iszero(d)",original_index)
 SOURCE_CHECKS["original_canonical_finite_diagonal_predicates"]=true
end

original_make(B)=C.take_native!(C.native(B))
function unsupported(B,backend,n;joint_cache=nothing)
 native=JS._fr_existing_backend(B,Val(:native),JS._NATIVE_PIVOT_DEFAULT,backend)
 if backend isa JS.UMFPACKBackend
  # Identical unsupported-scale/L branch of _trial_direct_factor; no second LU
  # or second scaling verification. Native identity U remains authoritative.
  base=JS.TrialLowerBackend(spzeros(n,n),collect(1:n),ones(n),false,nothing,false,backend,zeros(n))
  fields=map(name->getfield(native,name),fieldnames(typeof(native)))
  native=JS.ForrestTomlinFactorization{Float64,JS.TrialLowerBackend}(base,Base.tail(fields)...)
 end
 note("unsupported_builds")
 C.take_native!(native;joint_cache)
end

# Validate in original ascending stable-column order. Each U entry is copied
# once into its final owned packed column, then scattered into both row arrays.
# Owner tokens are temporary count/cursor storage, never an additional vector.
function pack(U::SparseMatrixCSC{T,Int},q::Vector{Int},pos::Vector{Int}) where T<:Union{Float32,Float64}
 n=size(U,1);size(U,2)==n||throw(DimensionMismatch("basis matrix must be square"))
 length(q)==length(pos)==n||throw(DimensionMismatch("column maps"))
 order=JS.UpperRowOrder(n)
 upper=Vector{JS.PackedUpperColumn{T,JS.UpperRowIndices}}(undef,n)
 tokens=zeros(UInt,n);finite=true
 for cid in 1:n
  j=pos[cid];count=U.colptr[j+1]-U.colptr[j]
  ids=Vector{Int}(undef,count);values=Vector{T}(undef,count);previous=0
  for (slot,source) in enumerate(nzrange(U,j))
   row=order.positions[U.rowval[source]]
   previous<row<=j||throw(ArgumentError("noncanonical input upper"));previous=row
   value=U.nzval[source];finite &= isfinite(value)
   ids[slot]=row;values[slot]=value;tokens[row]+=UInt(1)
  end
  col=JS.PackedUpperColumn{T}(JS.UpperRowIndices(ids,order),values);upper[j]=col
  diagonal=JS._upper_diagonal(col,j);finite &= isfinite(diagonal)&&!iszero(diagonal)
 end
 rows=Vector{Vector{Int}}(undef,n);values=Vector{Vector{T}}(undef,n)
 for rid in 1:n
  count=Int(tokens[rid]);rows[rid]=Vector{Int}(undef,count);values[rid]=Vector{T}(undef,count);tokens[rid]=0
 end
 for cid in 1:n
  col=upper[pos[cid]]
  for slot in eachindex(col.indices.ids)
   rid=col.indices.ids[slot];destination=Int(tokens[rid])+1;tokens[rid]=UInt(destination)
   rows[rid][destination]=cid;values[rid][destination]=col.values[slot]
  end
 end
 for rid in 1:n;tokens[rid]=objectid(rows[rid]);end
 cache=RV.Cache(values,tokens,objectid(upper),0,true)
 upper,rows,cache,finite
end

function from_upper(base,U::SparseMatrixCSC{T,Int},q::Vector{Int};joint_cache=nothing) where T<:Union{Float32,Float64}
 pos=invperm(q);upper,rows,cache,finite=pack(U,q,pos);n=length(q)
 row_cache=JS.TriangularRowCache(T,n)
 f=C.Factor(base,upper,copy(q),pos,JS.ForrestTomlinUpdate{T}[],zeros(T,n),zeros(T,n),rows,
  JS.ForrestTomlinUpdate{T}[],0,nothing,row_cache,Int[],falses(n),Int[],zeros(Int,n),0,
  C.select_joint(T,n,Main.BtranReuse.ENABLED,joint_cache),cache)
 row_cache.upper_prefix_safe=finite
 RV.sample!(f,:build)
 f
end

function make(B::AbstractMatrix{Float64};joint_cache=nothing)
 # Same original constructor type guard and same native LU/pivot policy.
 JS._supported_value_type(Float64)||throw(ArgumentError("unsupported basis value type: Float64"))
 backend=JS._factorize_basis(B,Val(:native),JS._NATIVE_PIVOT_DEFAULT);n=JS._backend_dimension(backend)
 note("native_factorizations")
 backend isa JS.UMFPACKBackend||return unsupported(B,backend,n;joint_cache)
 F=backend.factorization
 if isnothing(F)
  base=JS.TrialLowerBackend(spzeros(0,0),Int[],Float64[],false,nothing,false,nothing,Float64[])
  f=from_upper(base,spzeros(0,0),Int[];joint_cache)
 else
  L,U,p,q,scaling=F.L,F.U,F.p,F.q,F.Rs
  divide=JS._umfpack_scale_mode(F,L,U,p,q,scaling);note("scaling_verifications")
  valid_lower=all(i->L.colptr[i]<L.colptr[i+1] && L.rowval[L.colptr[i]]==i && L.nzval[L.colptr[i]]==1.0,1:n)
  if isnothing(divide)||!valid_lower;return unsupported(B,backend,n;joint_cache);end
  base=JS.TrialLowerBackend(L,p,scaling,divide,nothing,false,nothing,zeros(n))
  f=from_upper(base,U,q;joint_cache)
 end
 note("fused_builds");observe!(f);f
end
# Non-Float64 native constructor remains original; pack itself is tested in F32.
make(B::AbstractMatrix)=original_make(B)

function observe!(f)
 AUDIT&&ACTIVE[]||return f
 entries=sum(c->length(c.values),f.upper;init=0)
 note("builds");note("dimensions",length(f.upper));note("upper_entries",entries)
 cap(v)=length(getfield(v,:ref).mem)
 push!(SAMPLES,Dict("dimension"=>length(f.upper),"upper_entries"=>entries,
  "upper_capacity"=>sum(c->cap(c.values),f.upper;init=0),
  "upper_index_capacity"=>sum(c->cap(c.indices.ids),f.upper;init=0),
  "row_index_capacity"=>sum(cap,f.row_columns;init=0),
  "row_value_capacity"=>sum(cap,f.values_cache.values;init=0)))
 f
end
function reference_make(B)
 f=original_make(B);observe!(f);f
end
function install!()
 install_backend_constructor!()
 # Both arms install identical mode-check call sites. Toggle only cold builder.
 @eval C function Factor(B::AbstractMatrix{Float64})
  Main.FusedBuild.ENABLED ? Main.FusedBuild.make(B) : Main.FusedBuild.reference_make(B)
 end
 @eval JS function _basis_factorization(B::AbstractMatrix{Float64},options::SolverOptions{Float64,:forrest_tomlin,:native})
  @assert options.simplex_strategy===:legacy
  f=Main.ChainFT.Factor(B)
  Main.modecheck!(f,:construct)
 end
 SOURCE_CHECKS["cold_factory_and_atomic_refactor_only"]=true
 nothing
end
end
