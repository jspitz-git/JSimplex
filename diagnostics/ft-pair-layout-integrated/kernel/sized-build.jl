# Candidate-only cold builder. Existing row cache and all hot kernels unchanged.
@eval RowValues begin
const EXACT_BUILD=get(ENV,"FT_ROW_ALLOC","1")=="1"
function exact_build(f)
 T=eltype(f.work);n=length(f.upper)
 values=Vector{Vector{T}}(undef,n);row_ids=zeros(UInt,n)
 for rid in 1:n
  values[rid]=Vector{T}(undef,length(f.row_columns[rid]))
 end
 cache=Cache(values,row_ids,UInt(0),-1,false)
 # Source build_index already validated U and constructed sorted stable CIDs.
 # row_ids is temporary fill-cursor storage, replaced with original owner tokens
 # before publication. No extra retained O(m) cursor or per-coefficient lookup.
 for cid in 1:n
  col=f.upper[f.positions[cid]]
  for slot in eachindex(col.indices.ids)
   rid=col.indices.ids[slot];destination=Int(row_ids[rid])+1
   row_ids[rid]=UInt(destination)
   values[rid][destination]=col.values[slot]
  end
 end
 cache
end
end
