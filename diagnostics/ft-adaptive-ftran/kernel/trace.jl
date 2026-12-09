module Trace
using SHA
const ACTIVE=Ref(false)
const EVENTS=Ref(SHA.SHA2_256_CTX())
const STATES=Ref(SHA.SHA2_256_CTX())
const GUARDS=Ref(SHA.SHA2_256_CTX())
const BUF=zeros(UInt64,7)
const LATEST=Ref{Any}(nothing)
const COUNTS=zeros(Int,4)
function reset!()
    EVENTS[]=SHA.SHA2_256_CTX();STATES[]=SHA.SHA2_256_CTX();GUARDS[]=SHA.SHA2_256_CTX()
    fill!(COUNTS,0);LATEST[]=nothing;ACTIVE[]=true
end
function checkpoint(w)
    for a in (w.basis.basic_indices,w.basis.states,w.primal,w.reduced_costs,w.costs,w.pricing_weights)
        SHA.update!(STATES[],reinterpret(UInt8,a))
    end
end
function observer(event,w)
    ACTIVE[] || return
    if event in (:pivot_completed,:flip_completed)
        BUF[1]=UInt64(w.progress.iteration_offset);BUF[2]=UInt64(w.iterations)
        BUF[3]=reinterpret(UInt64,Int64(w.scratch.selected_row))
        BUF[4]=reinterpret(UInt64,Int64(w.scratch.selected_entering))
        BUF[5]=reinterpret(UInt64,Float64(w.scratch.last_primal_step))
        BUF[6]=reinterpret(UInt64,Float64(w.scratch.last_dual_step))
        BUF[7]=event==:pivot_completed ? 1 : 2
        SHA.update!(EVENTS[],reinterpret(UInt8,BUF))
        w.iterations%80==0 && checkpoint(w)
    end
    LATEST[]=w;nothing
end
function guard(kind,w,parameter,result)
    ACTIVE[] || return
    BUF[1]=UInt64(kind);BUF[2]=UInt64(w.progress.iteration_offset);BUF[3]=UInt64(w.iterations)
    BUF[4]=kind==1 ? UInt64(parameter) : reinterpret(UInt64,Float64(parameter))
    BUF[5]=kind==1 ? reinterpret(UInt64,result) : UInt64(result);BUF[6]=0;BUF[7]=0
    SHA.update!(GUARDS[],reinterpret(UInt8,BUF))
    COUNTS[kind==1 ? 1 : 3]+=1
    COUNTS[kind==1 ? 2 : 4]+=kind==1 ? (!isfinite(result)||result>1) : !result
    nothing
end
end
for name in (:_dual_row_residual_ratio,:_dual_direction_residual_ok!)
    source=read(joinpath(dirname(pathof(JS)),"dual_simplex.jl"),String)
    ex,_=Meta.parse(source,first(findfirst("function "*string(name)*"(",source)))
    sig=ex.args[1];while sig.head!=:call;sig=sig.args[1];end
    sig.args[1]=Symbol("_si_saved_",name);Core.eval(JS,ex)
end
@eval JS begin
    function _dual_row_residual_ratio(w::SimplexWorkspace{Float64},rho::Vector{Float64},row::Int)
        r=_si_saved__dual_row_residual_ratio(w,rho,row)
        Main.Trace.guard(1,w,row,r);r
    end
    function _dual_direction_residual_ok!(w::SimplexWorkspace{Float64},d::Vector{Float64},p::Float64)
        r=_si_saved__dual_direction_residual_ok!(w,d,p)
        Main.Trace.guard(2,w,p,r);r
    end
end
