# Audit-only: recompute complete unit BTRAN with unchanged native body.
module FullOracle
using SparseArrays
const JS=Main.JS
const ACTIVE=Ref(false)
const COUNTS=Dict{String,Int}()
const ORACLE_WORK=Dict{String,Int}()
const SAMPLES=Dict{String,Any}[]
const MAX_PAYLOAD=Ref(0)
mutable struct Scratch
 result::Vector{Float64};work::Vector{Float64};spike::Vector{Float64}
 lower_work::Vector{Float64};row::Vector{Float64};output::Vector{Float64}
end
Scratch(n)=Scratch((zeros(n) for _ in 1:6)...)
const STATES=WeakKeyDict{Any,Scratch}()
reset!()=(empty!(COUNTS);empty!(ORACLE_WORK);empty!(SAMPLES);empty!(STATES);MAX_PAYLOAD[]=0;ACTIVE[]=true;nothing)
header(c)=(c.slot,c.age,c.valid,c.enabled,c.beta,c.reason,c.certified_touch)
function memory(f,kind)
 c=get(Main.SparseRoute.STATES,f,nothing)
 Dict{String,Any}("kind"=>kind,"dimension"=>length(f.work),"has_context"=>!isnothing(c),
 "owned_capacity_bytes"=>isnothing(c) ? 0 : Main.SparseRoute.payload(c),
 "context_reachable_bytes"=>isnothing(c) ? 0 : Base.summarysize(c),
 "holds_current_lower"=>isnothing(c)||isnothing(c.lower)||c.lower===f.base.lower,
 "has_lower_index"=>!isnothing(c)&&!isempty(c.cols),
 "column_capacity_within_current_bound"=>isnothing(c)||length(c.cols.ref.mem)<=2max(length(f.work),nnz(f.base.lower)-length(f.work)))
end
function sample!(f,kind)
 ACTIVE[]||return
 d=memory(f,kind);@assert d["holds_current_lower"]&&d["column_capacity_within_current_bound"];push!(SAMPLES,d)
end
function check!(destination,f,rhs)
 ACTIVE[]||return
 n=length(f.work);s=get!(()->Scratch(n),STATES,f)
 @assert length(s.work)==n && Main.expected_factor(f)
 @assert destination!==f.work&&destination!==f.spike&&destination!==f.base.work "audit oracle requires ordinary external output; alias contract separately unit-tested"
 copyto!(s.result,destination);copyto!(s.work,f.work);copyto!(s.spike,f.spike)
 copyto!(s.lower_work,f.base.work);copyto!(s.row,f.joint.row);h=header(f.joint)
 old=Main.SparseRoute.ENABLED[];oldactive=Main.BtranReuse.ACTIVE[]
 counts=copy(Main.SparseRoute.COUNTS);chain=copy(Main.ChainFT.COUNTS)
 reads=Main.RowValues.READS[]
 try
  Main.SparseRoute.ENABLED[]=false;Main.BtranReuse.ACTIVE[]=false
  JS._sr_saved_transpose!(s.output,f,rhs)
  @assert isequal(s.result,s.output) "unit BTRAN output differs from unchanged native"
  @assert isequal(s.work,f.work)&&isequal(s.spike,f.spike)&&isequal(s.lower_work,f.base.work) "unit BTRAN scratch differs"
  @assert isequal(s.row,f.joint.row)&&isequal(h,header(f.joint)) "captured U-transform or header differs"
  @assert isequal(destination,s.result)
  COUNTS["unit_btran_exact"]=get(COUNTS,"unit_btran_exact",0)+1
  COUNTS["compared_vector_entries"]=get(COUNTS,"compared_vector_entries",0)+6n
  for (k,v) in Main.SparseRoute.COUNTS;ORACLE_WORK[k]=get(ORACLE_WORK,k,0)+v-get(counts,k,0);end
 finally
  Main.SparseRoute.ENABLED[]=old;Main.BtranReuse.ACTIVE[]=oldactive
  empty!(Main.SparseRoute.COUNTS);merge!(Main.SparseRoute.COUNTS,counts)
  empty!(Main.ChainFT.COUNTS);merge!(Main.ChainFT.COUNTS,chain)
  Main.RowValues.READS[]=reads
 end
 c=get(Main.SparseRoute.STATES,f,nothing)
 if !isnothing(c)
  @assert c.owner==objectid(f)&&c.n==n&&!c.active
  MAX_PAYLOAD[]=max(MAX_PAYLOAD[],Main.SparseRoute.payload(c))
 end
 nothing
end
report()=Dict("checked"=>get(COUNTS,"unit_btran_exact",0),"counts"=>copy(COUNTS),"oracle_work_excluded_from_route_counts"=>copy(ORACLE_WORK),"samples"=>copy(SAMPLES),"max_one_context_owned_bytes"=>MAX_PAYLOAD[],"oracle_numeric_capacity_bytes"=>sum(sum(sizeof(v.ref.mem) for v in (s.result,s.work,s.spike,s.lower_work,s.row,s.output)) for s in values(STATES);init=0))
end
function find_route_function(name)
 root=Meta.parseall(read(ROUTE_PATH,String));found=Expr[]
 function visit(x)
  x isa Expr||return
  if x.head===:function&&signature(x).args[1]===name;push!(found,x);end
  foreach(visit,x.args)
 end
 visit(root);deepcopy(only(found))
end
ex=find_route_function(:transpose_solve!);signature(ex).args[1]=:_srf_saved_transpose!;Core.eval(JS,ex)
ex=find_route_function(:refactorize!);signature(ex).args[1]=:_srf_saved_refactor!;Core.eval(JS,ex)
@eval JS begin
 function transpose_solve!(destination::Vector{Float64},factor::Main.ChainFT.Factor{Float64},rhs::_UnitTransposeRHS{Float64})
  result=_srf_saved_transpose!(destination,factor,rhs)
  Main.FullOracle.check!(destination,factor,rhs)
  result
 end
 function refactorize!(f::Main.ChainFT.Factor{T},B::AbstractMatrix{T}) where T
  Main.FullOracle.sample!(f,"pre_refactor")
  result=_srf_saved_refactor!(f,B)
  if Main.FullOracle.ACTIVE[]
   c=get(Main.SparseRoute.STATES,f,nothing)
   @assert isnothing(c)||(isnothing(c.lower)&&isempty(c.cols)&&!c.active)
  end
  Main.FullOracle.sample!(f,"post_refactor")
  result
 end
end
