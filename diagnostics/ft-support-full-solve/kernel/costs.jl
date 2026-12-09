include("ast-wrapper.jl")
module Costs
const JS=Main.JS
const LABELS=(:enter_dse,:enter_other,:dse_ftran,:bfrt,:other_forward,:pipeline_btran,
 :ordinary_ftran,:btran,:update,:refactor,:construction,:basis_matrix,
 :pair_route,:pair_enter_bridge,:pair_kernel,:pair_weights_bridge,:pair_take,:pair_copy,
 :weights_all,:weights_math,:pricing_transition)
const ACTIVE=Ref(false);const DEPTH=Ref(0);const ORIGINAL_ROWS=Ref(0)
const CHILDREN=zeros(UInt64,128);const LABEL_DEPTH=zeros(Int,length(LABELS))
const NS=zeros(UInt64,length(LABELS),3);const INCLUSIVE=zeros(UInt64,length(LABELS),3)
const CALLS=zeros(Int,length(LABELS),3);const OUTER=zeros(Int,length(LABELS),3)
const CTX=zeros(Int,128);const IDS=zeros(Int,128)
const TRANSITIONS=Dict{String,Any}[]
const SCOPE_FTRAN=zeros(UInt64,length(LABELS),3)
const SCOPE_FTRAN_CALLS=zeros(Int,length(LABELS),3)
context(ws)=size(ws.problem.A,1)==ORIGINAL_ROWS[] ? 3 : 2
factor_context(f)=length(f.work)==ORIGINAL_ROWS[] ? 3 : 2
function pipeline_id(ws,transposed,operation,prepared)
 transposed&&return 6
 operation===:weight_ftran&&return 3
 operation===:bfrt&&return 4
 prepared ? (JS._weight_pricing(ws,:dual)===:steepest_edge ? 1 : 2) : 5
end
function enter(id,c::Int=0)
 ACTIVE[]||return (UInt64(0),0,0,false)
 d=DEPTH[]+1;checkbounds(CHILDREN,d)
 c=c==0 ? (d>1 ? CTX[d-1] : 1) : c
 outer=LABEL_DEPTH[id]==0;LABEL_DEPTH[id]+=1;DEPTH[]=d
 CHILDREN[d]=0;CTX[d]=c;IDS[d]=id
 (time_ns(),d,c,outer)
end
function leave(id,t)
 started,d,c,outer=t;d==0&&return nothing
 @assert d==DEPTH[]
 elapsed=time_ns()-started;@assert elapsed>=CHILDREN[d]
 NS[id,c]+=elapsed-CHILDREN[d];CALLS[id,c]+=1
 if outer;INCLUSIVE[id,c]+=elapsed;OUTER[id,c]+=1;end
 if id==7 && outer
  for parent in (d-1):-1:1
   if IDS[parent]<=6
    SCOPE_FTRAN[IDS[parent],c]+=elapsed;SCOPE_FTRAN_CALLS[IDS[parent],c]+=1;break
   end
  end
 end
 d>1&&(CHILDREN[d-1]+=elapsed)
 LABEL_DEPTH[id]-=1;DEPTH[]-=1;nothing
end
function reset!(n)
 @assert DEPTH[]==0
 for a in (CHILDREN,LABEL_DEPTH,NS,INCLUSIVE,CALLS,OUTER,CTX,IDS,SCOPE_FTRAN,SCOPE_FTRAN_CALLS);fill!(a,0);end
 empty!(TRANSITIONS);ORIGINAL_ROWS[]=n;ACTIVE[]=true
end
function report()
 @assert DEPTH[]==0&&all(iszero,LABEL_DEPTH)
 Dict("scopes"=>Dict(string(label)=>Dict("exclusive_seconds"=>sum(NS[i,:])/1e9,
  "inclusive_seconds"=>sum(INCLUSIVE[i,:])/1e9,"calls"=>sum(CALLS[i,:]),"outer_calls"=>sum(OUTER[i,:]),
  "ordinary_ftran_inside_seconds"=>sum(SCOPE_FTRAN[i,:])/1e9,"ordinary_ftran_inside_calls"=>sum(SCOPE_FTRAN_CALLS[i,:]),
  "contexts"=>[Dict("context"=>c,"exclusive_seconds"=>NS[i,c]/1e9,"inclusive_seconds"=>INCLUSIVE[i,c]/1e9,"calls"=>CALLS[i,c]) for c in 1:3]) for (i,label) in enumerate(LABELS)),
 "transitions"=>copy(TRANSITIONS),"sum_exclusive_seconds"=>sum(NS)/1e9,"original_rows"=>ORIGINAL_ROWS[])
end
function transition!(ws,reason,stored,actual)
 ACTIVE[]||return
 @assert length(TRANSITIONS)<64
 push!(TRANSITIONS,Dict("iteration"=>ws.iterations,"offset"=>ws.progress.iteration_offset,
  "rows"=>size(ws.problem.A,1),"reason"=>reason,"stored_weight"=>repr(stored),"actual_weight"=>repr(actual),
  "devex_fallback"=>ws.dual_devex_fallback,"effective_weight_rule"=>string(JS._weight_pricing(ws,:dual))))
 nothing
end
function pair_copy!(out,tau)
 t=enter(18)
 try;copyto!(out,tau)
 finally;leave(18,t);end
end
end
const COST_BODY_CHECKS=Dict{String,Bool}()
function cost_name(ex)
 ex isa Expr&&ex.head in (:function,:(=))&&ex.args[1] isa Expr||return nothing
 sig=ex.args[1]
 while sig isa Expr&&sig.head in (:where,:(::));sig=sig.args[1];end
 sig isa Expr&&sig.head===:call||return nothing
 n=sig.args[1];n isa Expr&&n.head===:. ? n.args[end].value : n
end
function cost_exprs(file,name;nested=false)
 output=Expr[]
 function visit(ex)
  ex isa Expr||return
  cost_name(ex)===name&&(push!(output,deepcopy(ex));return)
  if nested||ex.head===:toplevel
   for a in ex.args;visit(a);end
  end
 end
 visit(Meta.parseall(read(file,String)));@assert !isempty(output) (file,name);output
end
function cost_wrap!(ex,mod,label;idexpr=nothing,ctxexpr=:(0),record=nothing)
 id=isnothing(idexpr) ? only(findall(==(label),Costs.LABELS)) : idexpr
 token=gensym(:clock);local_id=gensym(:clock_id);body=deepcopy(ex.args[2]);outro=:(Main.Costs.leave($local_id,$token))
 !isnothing(record)&&(outro=Expr(:block,outro,record))
 ex.args[2]=Expr(:block,:(local $local_id=$id),clock_body(body,token,:(Main.Costs.enter($local_id,$ctxexpr)),outro))
 @assert isequal(ex.args[2].args[2].args[2].args[1],body)
 COST_BODY_CHECKS[string(label,"|",ex.args[1])]=true
 Core.eval(mod,ex)
end
function cost_source!(file,name,label;kwargs...)
 for ex in cost_exprs(joinpath(dirname(pathof(JS)),file*".jl"),name);cost_wrap!(ex,JS,label;kwargs...);end
end
function install_costs!()
 cost_source!("hypersparse_pipeline",:_pipeline_basis_solve!,:pipeline;
  idexpr=:(Main.Costs.pipeline_id(ws,transposed,operation,prepare_update)),ctxexpr=:(Main.Costs.context(ws)))
 cost_source!("triangular_factorization",:_triangular_forward_solve!,:ordinary_ftran;ctxexpr=:(Main.Costs.factor_context(factor)))
 @assert isdefined(Main,:INSTALLED_BTRAN_AST)
 cost_wrap!(deepcopy(INSTALLED_BTRAN_AST),JS,:btran;ctxexpr=:(Main.Costs.factor_context(factor)))
 cost_wrap!(deepcopy(ROW_ROOT[]),ChainFT,:update;ctxexpr=:(Main.Costs.factor_context(f)))
 for ex in cost_exprs(joinpath(@__DIR__,"chain.jl"),:refactorize!;nested=true);cost_wrap!(ex,ChainFT,:refactor;ctxexpr=:(Main.Costs.factor_context(f)));end
 factory=only(filter(x->occursin("_trial_direct_factor",string(x)),cost_exprs(joinpath(@__DIR__,"install.jl"),:_basis_factorization;nested=true)))
 cost_wrap!(factory,JS,:construction)
 cost_source!("simplex",:_basis_matrix!,:basis_matrix)
 cost_source!("dual_simplex",:update_dual_pricing_weights!,:weights_all;ctxexpr=:(Main.Costs.context(workspace)))
 for ex in cost_exprs(joinpath(dirname(pathof(JS)),"dual_simplex.jl"),:update_dse!)
  COST_BODY_CHECKS["original_dse_unmodified"]=true
  cost_wrap!(ex,JS,:weights_math;ctxexpr=:(Main.Costs.context(workspace)))
 end
 if PairFT.ENABLED
  # Wrap exact installed light clones, leaving both original fallback helpers intact.
  for (name,label) in ((:_pair_direct_weights!,:weights_all),(:_pair_direct_dse!,:weights_math))
   cost_wrap!(deepcopy(LIGHT_CLONE_ASTS[name]),JS,label;ctxexpr=:(Main.Costs.context(workspace)))
  end
  for (name,label,file) in ((:state,:pair_route,"pair.jl"),(:timed_entering!,:pair_enter_bridge,"light.jl"),(:kernel!,:pair_kernel,"pair.jl"),(:weights!,:pair_weights_bridge,"light.jl"),(:direct_tau!,:pair_take,"light.jl"))
   for ex in cost_exprs(joinpath(@__DIR__,file),name;nested=true)
    ctx=name===:kernel! ? :(Main.Costs.factor_context(f)) : :(Main.Costs.context(ws))
    cost_wrap!(ex,PairFT,label;ctxexpr=ctx)
   end
  end
 end
 cost_source!("dual_simplex",:_switch_dual_pricing_to_devex!,:pricing_transition;
  ctxexpr=:(Main.Costs.context(workspace)),record=:(Main.Costs.transition!(workspace,reason,stored_weight,actual_weight)))
 nothing
end
