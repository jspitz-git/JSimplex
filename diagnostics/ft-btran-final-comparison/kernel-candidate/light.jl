# Explicit local tau ownership + specialization before capturing optional state.
const LIGHT_SOURCE_CHECKS=Dict{String,Bool}()
const LIGHT_CLONE_ASTS=Dict{Symbol,Expr}()
function light_replace(x,old,new,count=Ref(0))
 if x==old;count[]+=1;return deepcopy(new);end
 x isa Expr ? Expr(x.head,map(a->light_replace(a,old,new,count),x.args)...) : x
end
function light_clone!(name,newname,old,new,key)
 original=Meta.parse(definition("dual_simplex",name));ex=deepcopy(original)
 signature(ex).args[1]=newname;push!(signature(ex).args,:(prepared_tau::Vector{T}))
 count=Ref(0);ex=light_replace(ex,old,new,count);@assert count[]==1 key
 back=deepcopy(ex);@assert pop!(signature(back).args)==:(prepared_tau::Vector{T})
 signature(back).args[1]=Symbol(name);count=Ref(0);back=light_replace(back,new,old,count)
 @assert count[]==1&&isequal(back,original) key
 LIGHT_SOURCE_CHECKS[key]=true;LIGHT_CLONE_ASTS[newname]=deepcopy(ex);Core.eval(JS,ex)
end
light_clone!("update_dse!",:_pair_direct_dse!,
 :(tau = _checked_basis_solve!(workspace.scratch.tau,workspace,rho;operation=:weight_ftran)),
 :(tau = prepared_tau),"dse_inverse")
light_clone!("update_dual_pricing_weights!",:_pair_direct_weights!,
 :(update_dse!(workspace,rho,tableau_column,entering_index,pivot,dse_weight)),
 :(_pair_direct_dse!(workspace,rho,tableau_column,entering_index,pivot,dse_weight,prepared_tau)),"weights_inverse")
@eval PairFT begin
# Concrete state type is selected before constructing the diagnostic callback.
# This retains the original callback timing site without a union-captured box.
function timed_entering!(ws,column,s::S) where S
 JS._timed_simplex(ws,:ftran) do
  entering!(ws,column,s)
 end
end
function direct_tau!(ws,s::State)
 f=ws.factorization;out=ws.scratch.tau
 # Same original auxiliary solve's cache identity and two-slot eviction timing.
 JS._invalidate_prepared_destination!(f,out);JS._pipeline_changed!(ws,out)
 JS._invalidate_prepared_destination!(f,out);JS._begin_prepared_spike!(f,out)
 # DSE only reads this vector. No copy into unrelated workspace scratch.
 note("pairs_consumed");s.tau
end
function weights!(ws,rho,row,column,entering,pivot,norm,stop,s,refined)
 if !isnothing(s)
  f=ws.factorization
  valid=!refined&&s.factor_id==objectid(f)&&s.upper_id==objectid(f.upper)&&s.age==length(f.updates)
  if valid
   if AUDIT
    @assert isequal(s.rho,rho) "rho changed before direct tau consumption"
    resize!(s.oracle,length(rho));raw_single!(s.oracle,f,rho)
    @assert isequal(s.oracle,s.tau) "direct tau differs from independent FTRAN"
    note("oracle_equal")
   end
   tau=direct_tau!(ws,s)
   return JS._pair_direct_weights!(ws,rho,row,column,entering,pivot,norm,stop,tau)
  end
  note("discarded_after_recovery")
 end
 # The original update_dse! is never overridden in this variant.
 JS.update_dual_pricing_weights!(ws,rho,row,column,entering,pivot,norm,stop)
end
end
function install_light!()
 original=definition("dual_simplex","_dual_iteration_unchecked!");source=original
 edits=[
 ("    column = _pipeline_column_rhs!(workspace,entering_index)","    paired_state = Main.PairFT.state(workspace,stop_requested)\n    column = _pipeline_column_rhs!(workspace,entering_index)"),
 ("    tableau_column = _timed_simplex(workspace, :ftran) do\n        _pipeline_basis_solve!(workspace.scratch.row_solution,workspace,column;prepare_update=true)\n    end","    tableau_column = Main.PairFT.timed_entering!(workspace,column,paired_state)"),
 ("update_dual_pricing_weights!(workspace, rho, tableau_row, tableau_column,\n                                 entering_index, pivot, dse_weight, stop_requested)","Main.PairFT.weights!(workspace, rho, tableau_row, tableau_column,\n                                 entering_index, pivot, dse_weight, stop_requested,paired_state,refined_row)")]
 for (old,new) in edits
  @assert count(old,source)==1;source=replace(source,old=>new;count=1)
 end
 back=source
 for (old,new) in reverse(edits);back=replace(back,new=>old;count=1);end
 @assert back==original;LIGHT_SOURCE_CHECKS["iteration_inverse"]=true
 # Keep shared worker acceptance fields; three checks are the complete inverse
 # certificates for unchanged numerical kernel and the two original clones.
 merge!(PAIR_SOURCE_CHECKS,LIGHT_SOURCE_CHECKS)
 Core.eval(JS,Meta.parse(source))
end
install_light!()
