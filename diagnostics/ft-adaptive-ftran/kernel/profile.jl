include("meter.jl")
include("ast-wrapper.jl")
const METER_BODY_CHECKS=Dict{String,Bool}()
function function_name(ex)
 ex isa Expr && ex.head in (:function,:(=)) && ex.args[1] isa Expr||return nothing
 sig=ex.args[1]
 while sig isa Expr && sig.head in (:where,:(::));sig=sig.args[1];end
 sig isa Expr && sig.head===:call||return nothing
 n=sig.args[1]
 n isa Expr && n.head===:. ? n.args[end].value : n
end
function expressions(path,name;nested=false)
 result=Expr[]
 function visit(ex)
  ex isa Expr||return
  if function_name(ex)===name;push!(result,deepcopy(ex));return;end
  if nested || ex.head===:toplevel
   for a in ex.args;visit(a);end
  end
 end
 visit(Meta.parseall(read(path,String)));@assert !isempty(result) (path,name);result
end
function meter_expression!(ex,mod,label;rename=nothing)
 isnothing(rename)||(signature(ex).args[1]=rename)
 body=deepcopy(ex.args[2]);token=gensym(:clock_token)
 if label===:loop
  enter=:(Main.Meter.enter_loop(workspace));leave=:(Main.Meter.leave_loop(workspace,$token))
 else
  id=only(findall(==(label),Meter.LABELS))
  enter=:(Main.Meter.enter($id));leave=:(Main.Meter.leave($id,$token))
 end
 ex.args[2]=clock_body(body,token,enter,leave)
 # The original numerical AST is the try body, with original returns/throws.
 wrapped_try=only(x for x in ex.args[2].args if x isa Expr && x.head===:try)
 @assert isequal(wrapped_try.args[1],body)
 key=string(label,"|",ex.args[1]);@assert !haskey(METER_BODY_CHECKS,key)
 METER_BODY_CHECKS[key]=true;Core.eval(mod,ex);nothing
end
function meter_source!(file,name,label;rename=nothing)
 for ex in expressions(joinpath(dirname(pathof(JS)),file*".jl"),name)
  meter_expression!(ex,JS,label;rename)
 end
end
function install_clocks!()
 meter_source!("triangular_factorization",:_triangular_forward_solve!,:ftran)
 transpose=deepcopy(getfield(Main,:e));meter_expression!(transpose,JS,:btran)
 root=deepcopy(ROW_ROOT[]) # Both variants use their actual cached update root.
 meter_expression!(root,ChainFT,:update)
 for (name,label) in ((:refactorize!,:refactor),(:copy_basis_factorization,:copy))
  for ex in expressions(joinpath(@__DIR__,"chain.jl"),name;nested=true);meter_expression!(ex,ChainFT,label);end
 end
 factory=only(filter(ex->occursin("_trial_direct_factor",string(ex)),expressions(joinpath(@__DIR__,"install.jl"),:_basis_factorization;nested=true)))
 meter_expression!(factory,JS,:construction)
 meter_source!("simplex",:_basis_matrix!,:basis_matrix)
 nothing
end
