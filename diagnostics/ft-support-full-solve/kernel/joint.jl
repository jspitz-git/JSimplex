@eval ChainFT begin
struct UpperView{T,F} <: AbstractMatrix{T}
 factor::F
end
UpperView(f)=UpperView{eltype(f.work),typeof(f)}(f)
Base.size(v::UpperView)=(length(v.factor.upper),length(v.factor.upper))
Base.getindex(v::UpperView,i::Int,j::Int)=JS._upper_value(v.factor.upper[j],i)
function JS._compensated_transpose_components!(s,v::UpperView{T},x) where T<:Union{Float32,Float64}
 for j in eachindex(v.factor.upper)
  col=v.factor.upper[j]
  for p in eachindex(col.indices)
   JS._compensated_quality_term!(s,col.values[p],x[col.indices[p]],j)
  end
 end
 nothing
end
function capture!(f,rhs,order)
 c=f.joint;c.valid=false
 if c.enabled && rhs isa JS._UnitTransposeRHS && f.row_cache.upper_prefix_safe
  for i in eachindex(c.row);c.row[i]=f.work[order.order[i]];end
  c.slot=rhs.row;c.age=length(f.updates);c.valid=true;tally(:captures);tally(:capture_values,length(c.row))
 end
 nothing
end
function eligibility!(f::Factor{T},direction,pivot,k::Int) where T
 c=f.joint;n=length(f.upper)
 tally(:attempts)
 Base.Rounding.rounding(T)==RoundNearest && !get_zero_subnormals()||return :arithmetic_environment
 c.valid && c.slot==pivot && c.age==length(f.updates)||return :row_provenance
 f.row_cache.upper_prefix_safe && isnothing(f.sparse)||return :upper_invariant
 w=c.row;all(isfinite,w)||return :nonfinite_row
 all(iszero,@view w[1:k-1])||return :invalid_prefix
 isfinite(w[k])&&!iszero(w[k])||return :row_diagonal
 fill!(c.mu,zero(T));empty!(c.indices);c.mu[k]=one(T)
 for i in k+1:n
  g=w[i]/w[k]
  isfinite(g)&&abs(g)<=one(T)||return :multiplier_bound
  !iszero(w[i])&&iszero(g)&&return :multiplier_underflow
  c.mu[i]=g;iszero(g)||push!(c.indices,i)
 end
 fill!(c.rhs,zero(T));u=JS._upper_diagonal(f.upper[k],k)
 isfinite(u)&&!iszero(u)||return :source_diagonal
 c.rhs[k]=u
 policy=T===Float32 ? POLICY32 : POLICY64
 tally(:quality_checks);AUDIT_WORK && tally(:quality_entries,sum(x->length(x.values),f.upper;init=0))
 q=transformation_quality!(c,f,k,policy)
 !isnothing(q)&&q.finite&&q.reliable||return :row_quality
 beta=f.spike[k]
 all(isfinite,f.spike)||return :nonfinite_spike
 for i in c.indices;beta+=c.mu[i]*f.spike[i];end
 expected=u*direction[pivot]
 bound=policy.pivot_error_tolerance*max(abs(beta),abs(expected))
 JS._pivot_agrees(beta,expected,bound)||return :pivot_agreement
 c.beta=beta;:accepted
end
function joint_update!(f::Factor{T},p) where T
 c=f.joint;n=length(f.upper);order=JS._upper_order(f.upper);moved=order.order[p];cid=f.column_order[p]
 # All admission checks finished; invalidation begins the same mutation contract as native.
 JS._begin_upper_update!(f,p)
 for rid in f.upper[p].indices.ids
  entries=f.row_columns[rid];slot=searchsortedfirst(entries,cid)
  @assert slot<=length(entries)&&entries[slot]==cid;deleteat!(entries,slot)
 end
 f.spike[p]=c.beta
 JS._rotate_columns!(f,p)
 for rid in f.upper[n].indices.ids
  entries=f.row_columns[rid];insert!(entries,searchsortedfirst(entries,cid),cid)
 end
 empty!(f.affected);append!(f.affected,f.row_columns[moved])
 for colid in f.affected
  j=f.positions[colid];col=f.upper[j]
  if j==n;JS._move_stable_upper_entry!(col,p,n)
  else;setvalue!(f,j,p,zero(T));end
 end
 JS._rotate_upper_order!(order,p,n)
 indices,multipliers,swapped=JS._take_triangular_update_buffers!(f)
 for i in c.indices;push!(indices,i-1);push!(multipliers,c.mu[i]);end
 push!(f.updates,JS.ForrestTomlinUpdate{T}(p,indices,multipliers,swapped))
 tally(:joint_updates);tally(:joint_multipliers,length(indices));tally(:incidence_columns,length(f.affected))
 JS._finish_upper_update!(f)
end
function JS.replace_column!(f::Factor,d::AbstractVector,p::Integer;zero_tolerance::Real=1e-12)
 k=JS._prepare_spike!(f,d,p,zero_tolerance)
 reason=f.joint.enabled ? eligibility!(f,d,p,k) : :disabled
 f.joint.reason=reason;f.joint.valid=false
 if reason===:accepted
  joint_update!(f,k)
 else
  tally(reason);tally(:native_updates);native_update_prepared!(f,d,p,k)
 end
end
end
# Same public transpose body and numerical calls, inserting only an owned copy
# between the upper-transpose solve and the original history/backend finish.
e=Meta.parse(definition("triangular_factorization","transpose_solve!"))
function specialize(x)
 x===:AbstractTriangularBasisFactorization && return :(Main.ChainFT.Factor)
 x isa Expr ? Expr(x.head,map(specialize,x.args)...) : x
end
e.args[1]=specialize(e.args[1])
function inject_capture(x)
 x isa Expr||return x
 if x.head===:return && x.args[1] isa Expr && x.args[1].head===:call && x.args[1].args[1]===:_finish_triangular_transpose!
  return Expr(:block,:(Main.ChainFT.capture!(factor,source,order)),x)
 end
 Expr(x.head,map(inject_capture,x.args)...)
end
e.args[2]=inject_capture(e.args[2]);Core.eval(JS,e)

include("sparse-quality.jl")
