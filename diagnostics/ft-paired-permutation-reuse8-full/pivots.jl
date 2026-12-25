module PhaseFT
using SHA
const ACTIVE=Ref(false)
const TRACE=NTuple{10,Int}[]
const LEAVING=Ref(0)
const RECORD=Ref(0)
function reset!()
    empty!(TRACE)
    sizehint!(TRACE,175000)
    RECORD[]=LEAVING[]=0
    ACTIVE[]=true
end
@inline function track_leaving!(ws,row)
    ACTIVE[] || return nothing
    RECORD[]=row
    LEAVING[]=ws.basis.basic_indices[row]
    nothing
end
function event!(w,reason)
    ACTIVE[] && (reason===:pivot_completed || reason===:flip_completed) || return nothing
    s=w.scratch
    row=reason===:pivot_completed ? s.selected_row : 0
    entering=s.selected_entering
    actual=row>0 ? w.basis.basic_indices[row] : 0
    if reason===:pivot_completed
        @assert row>0 && entering==actual && row==RECORD[] && LEAVING[]>0
    end
    push!(TRACE,(w.progress.iteration_offset,w.iterations,w.progress.refactorization_offset+w.refactorizations,
          length(w.factorization.updates),row,LEAVING[],entering,actual,
          reinterpret(Int,Float64(s.last_primal_step)),reinterpret(Int,Float64(s.last_dual_step))))
    RECORD[]=LEAVING[]=0
    nothing
end
function report()
    ACTIVE[]=false
    @assert !isempty(TRACE)
    raw=reinterpret(UInt8,TRACE)
    return Dict("pivot_sha256"=>bytes2hex(sha256(raw)), "events"=>length(TRACE),
        "flips"=>count(x->x[5]==0,TRACE),
        "window_sha256"=>[bytes2hex(sha256(reinterpret(UInt8,view(TRACE,i:min(length(TRACE),i+23999))))) for i in 1:24000:length(TRACE)])
end
function install!()
    J=Main.JS
    old=:(replace_column!(ws.factorization,column,row;zero_tolerance))
    update=Meta.parse(Main.definition("simplex_pivot","_replace_pivot_column!"))
    replacement=Expr(:block,:(Main.PhaseFT.track_leaving!(ws,row)),old)
    edit=Main.SparseElimination.replace_checked
    updated=edit(update,old,replacement)
    @assert isequal(edit(updated,replacement,old),update)
    Core.eval(J,updated)
    @eval J function _simplex_event!(workspace::SimplexWorkspace,reason::Symbol)
        Main.PhaseFT.event!(workspace,reason)
        Main.MediumSpikeReference.observe!(workspace,reason)
        _diagnostic_event!(workspace.progress.diagnostics,reason,workspace)
    end
end
end
