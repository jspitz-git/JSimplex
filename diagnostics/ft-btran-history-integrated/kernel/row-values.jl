module RowValues
using JSimplex
const JS=JSimplex
const AUDIT=get(ENV,"FT_ROW_ORACLE","0")=="1"
const READS=Ref(0)
const FALLBACK_ROWS=Ref(0)
const INVALIDATIONS=Dict{Symbol,Int}()
const SAMPLES=Vector{Dict{String,Any}}()
mutable struct Cache{T}
 values::Vector{Vector{T}}
 row_ids::Vector{UInt}
 upper_id::UInt
 age::Int
 valid::Bool
end
Cache(::Type{T},n) where T=Cache([T[] for _ in 1:n],zeros(UInt,n),UInt(0),-1,false)
@inline function invalidate!(f,reason=:explicit)
 c=f.values_cache
 if AUDIT && c.valid;INVALIDATIONS[reason]=get(INVALIDATIONS,reason,0)+1;end
 c.valid=false;nothing
end
@inline function acquire(f)
 c=f.values_cache
 if c.valid && (!f.joint.enabled || Main.BtranReuse.compatible(f)) && isnothing(f.sparse) && c.upper_id==objectid(f.upper) && c.age==length(f.updates) && length(c.values)==length(f.row_columns)
  return c
 end
 invalidate!(f,:token);nothing
end
@inline function row(c::Cache,f,rid)
 c.valid||return nothing
 entries=f.row_columns[rid];v=c.values[rid]
 if objectid(entries)!=c.row_ids[rid] || length(v)!=length(entries)
  invalidate!(f,:header);return nothing
 end
 v
end
@inline function value(c,f,j,row,v,slot)
 x=v[slot]
 if AUDIT
  old=JS._upper_value(f.upper[j],row)
  if !samebits(x,old)
   invalidate!(f,:oracle)
   throw(JS.DiagnosticObserverFailure("row coefficient differs from authoritative U"))
  end
  READS[]+=1
 end
 x
end
samebits(x::T,y::T) where T<:Union{Float32,Float64}=reinterpret(T===Float32 ? UInt32 : UInt64,x)==reinterpret(T===Float32 ? UInt32 : UInt64,y)
@inline function remove!(c,f,rid,slot)
 v=row(c,f,rid);isnothing(v)||deleteat!(v,slot);slot
end
@inline function insert_value!(c,f,rid,slot,value)
 v=row(c,f,rid);isnothing(v)||insert!(v,slot,value);slot
end
# Offline/audit full check; never called by a plain update.
function exact(f)
 c=f.values_cache;c.valid||return false
 c.upper_id==objectid(f.upper)&&c.age==length(f.updates)||return false
 for rid in eachindex(f.row_columns)
  entries=f.row_columns[rid];v=c.values[rid]
  length(v)==length(entries)&&objectid(entries)==c.row_ids[rid]||return false
  for k in eachindex(entries)
   j=f.positions[entries[k]];col=f.upper[j];p=findfirst(==(rid),col.indices.ids)
   isnothing(p)&&return false
   samebits(v[k],col.values[p])||return false
  end
 end
 true
end
function sample!(f,kind)
 AUDIT||return
 c=f.values_cache
 # Current runtime uses Julia 1.13 Vector MemoryRef; report capacity, including headroom.
 cap=sum(v->length(getfield(v,:ref).mem),c.values;init=0)
 push!(SAMPLES,Dict("kind"=>string(kind),"age"=>length(f.updates),"dimension"=>length(f.upper),
  "live_items"=>sum(length,c.values;init=0),"capacity_items"=>cap,
  "value_payload_capacity_bytes"=>cap*sizeof(eltype(f.work)),"cache_julia_reachable_bytes"=>Base.summarysize(c),
  "id_incidence_julia_reachable_bytes"=>Base.summarysize(f.row_columns),"valid"=>c.valid))
 nothing
end
function reset!()
 READS[]=0;FALLBACK_ROWS[]=0;empty!(INVALIDATIONS);empty!(SAMPLES)
end
end
