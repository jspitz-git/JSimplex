module Meter
const LABELS=(:ftran,:btran,:update,:refactor,:construction,:basis_matrix,:copy,
 :row_residual,:direction_residual,:native_correction,:finite_workspace,
 :dual_feasibility,:primal_feasibility,:row_selection,:pricing,:ratio,:weights,:recompute,:small_pivot,
 :prepare_spike,:begin_cache,:incidence_remove,:rotate_columns,:incidence_insert,:spike_scratch,
 :gather_row,:rotate_rows,:first_spike,:eliminate,:record_history,:finish_cache,
 :u_setvalue,:incidence_change,:incidence_union,:u_move_entry,:u_pack,:u_column_shift,:u_column_map,
 :prepare_cache,:prepare_fallback)
const ACTIVE=Ref(false);const DEPTH=Ref(0);const LOOPDEPTH=Ref(0);const CONTEXT=Ref(1)
const ORIGINAL_SHAPE=Ref((0,0));const MAXDEPTH=Ref(0)
const CHILDREN=zeros(UInt64,128);const LABEL_DEPTH=zeros(Int,length(LABELS))
const NS=zeros(UInt64,length(LABELS),3);const INCLUSIVE=zeros(UInt64,length(LABELS),3)
const CALLS=zeros(Int,length(LABELS),3);const OUTER_CALLS=zeros(Int,length(LABELS),3)
const LOOP_NS=zeros(UInt64,3);const LOOP_STEPS=zeros(Int,3);const LOOP_ENTRIES=zeros(Int,3)
function reset!()
 @assert DEPTH[]==LOOPDEPTH[]==0 && all(iszero,LABEL_DEPTH)
 for a in (CHILDREN,LABEL_DEPTH,NS,INCLUSIVE,CALLS,OUTER_CALLS,LOOP_NS,LOOP_STEPS,LOOP_ENTRIES);fill!(a,0);end
 CONTEXT[]=1;MAXDEPTH[]=0;nothing
end
function enter(id,now::UInt64)
 ACTIVE[]||return (UInt64(0),0,0,false)
 d=DEPTH[]+1;checkbounds(CHILDREN,d)
 outer=LABEL_DEPTH[id]==0;LABEL_DEPTH[id]+=1;DEPTH[]=d;MAXDEPTH[]=max(MAXDEPTH[],d)
 CHILDREN[d]=0;(now,d,CONTEXT[],outer)
end
enter(id)=ACTIVE[] ? enter(id,time_ns()) : (UInt64(0),0,0,false)
function leave(id,token,now::UInt64)
 started,d,c,outer=token;d==0&&return
 @assert d==DEPTH[] && now>=started
 elapsed=now-started;@assert elapsed>=CHILDREN[d]
 NS[id,c]+=elapsed-CHILDREN[d];CALLS[id,c]+=1
 if outer;INCLUSIVE[id,c]+=elapsed;OUTER_CALLS[id,c]+=1;end
 d>1&&(CHILDREN[d-1]+=elapsed)
 LABEL_DEPTH[id]-=1;DEPTH[]-=1;nothing
end
leave(id,token)=token[2]==0 ? nothing : leave(id,token,time_ns())
function enter_loop(w)
 ACTIVE[]||return (UInt64(0),0,0,0)
 d=(LOOPDEPTH[]+=1);old=CONTEXT[]
 d==1&&(CONTEXT[]=size(w.problem.A)==ORIGINAL_SHAPE[] ? 3 : 2)
 (time_ns(),d,w.iterations,old)
end
function leave_loop(w,t)
 started,d,i,old=t;d==0&&return
 if d==1
  c=CONTEXT[];LOOP_NS[c]+=time_ns()-started;LOOP_STEPS[c]+=w.iterations-i;LOOP_ENTRIES[c]+=1
 end
 LOOPDEPTH[]-=1;CONTEXT[]=old;nothing
end
function report()
 @assert DEPTH[]==LOOPDEPTH[]==0 && all(iszero,LABEL_DEPTH)
 Dict(string(label)=>Dict("seconds"=>sum(NS[i,:])/1e9,"scope_calls"=>sum(CALLS[i,:]),
  "outer_calls"=>sum(OUTER_CALLS[i,:]),"inclusive_seconds"=>sum(INCLUSIVE[i,:])/1e9,
  "by_context"=>[Dict("context"=>c,"seconds"=>NS[i,c]/1e9,"scope_calls"=>CALLS[i,c],
   "outer_calls"=>OUTER_CALLS[i,c]) for c in 1:3]) for (i,label) in enumerate(LABELS))
end
end
