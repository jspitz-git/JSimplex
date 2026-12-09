module StageClock
const ACTIVE=Ref(false);const IN_UNIT=Ref(false)
const NS=Dict{String,UInt64}();const CALLS=Dict{String,Int}()
@inline start()=ACTIVE[]&&IN_UNIT[] ? time_ns() : UInt64(0)
function finish!(name,t)
 if t!=0
  NS[name]=get(NS,name,UInt64(0))+time_ns()-t;CALLS[name]=get(CALLS,name,0)+1
 end
 nothing
end
reset!()=(empty!(NS);empty!(CALLS);ACTIVE[]=true;nothing)
report()=Dict(k=>Dict("seconds"=>Float64(v)/1e9,"calls"=>CALLS[k]) for (k,v) in NS)
end
function profile_functions(root)
 out=Expr[]
 function visit(x)
  x isa Expr||return
  x.head===:function&&push!(out,x);foreach(visit,x.args)
 end
 visit(root);out
end
function clock_wrap!(mod,root,name,label)
 ex=deepcopy(only(filter(e->signature(e).args[1]===name,profile_functions(root))))
 saved=Symbol("_pc_saved_",name);signature(ex).args[1]=saved;Core.eval(mod,ex)
 ex=deepcopy(only(filter(e->signature(e).args[1]===name,profile_functions(root))))
 args=signature(ex).args[2:end];@assert all(a->a isa Symbol,args)
 ex.args[2]=quote
  local _pc_t=Main.StageClock.start()
  try
   return $saved($(args...))
  finally
   Main.StageClock.finish!($label,_pc_t)
  end
 end
 Core.eval(mod,ex)
end
root=Meta.parseall(read(joinpath(@__DIR__,"profile-route.jl"),String))
for (name,label) in ((:ensure_lower!,"lower.index"),(:original_upper!,"upper.native"),(:original_lower!,"lower.native"),(:original_finish!,"finish.native"))
 clock_wrap!(SparseRoute,root,name,label)
end
ex=deepcopy(only(filter(e->signature(e).args[1]===:transpose_solve!,profile_functions(root))))
signature(ex).args[1]=:_pc_saved_unit!;Core.eval(JS,ex)
@eval JS function transpose_solve!(destination::Vector{Float64},factor::Main.ChainFT.Factor{Float64},rhs::_UnitTransposeRHS{Float64})
 old=Main.StageClock.IN_UNIT[];Main.StageClock.IN_UNIT[]=Main.StageClock.ACTIVE[]
 t=Main.StageClock.start()
 try
  return _pc_saved_unit!(destination,factor,rhs)
 finally
  Main.StageClock.finish!("unit.total",t);Main.StageClock.IN_UNIT[]=old
 end
end
