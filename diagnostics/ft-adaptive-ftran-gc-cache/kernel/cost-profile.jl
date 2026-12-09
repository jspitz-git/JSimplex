module CostProfile
const ACTIVE=Ref(false)
const DATA=Dict{String,Vector{Float64}}()
reset!()=(empty!(DATA);ACTIVE[]=true;nothing)
function record(label,t)
 ACTIVE[]||return nothing
 row=get!(()->zeros(6),DATA,label)
 row[1]+=1;row[2]+=t.time;row[3]+=t.bytes;row[4]+=Base.gc_alloc_count(t.gcstats);row[5]+=t.gctime;row[6]+=t.compile_time
 nothing
end
report()=Dict(k=>Dict(zip(("calls","seconds","bytes","allocations","gc_seconds","compile_seconds"),v)) for (k,v) in DATA)
function function_expr(path,name)
 text=read(path,String);m=first(eachmatch(Regex("^function "*name*"\\(","m"),text));ex,_=Meta.parse(text,m.offset);ex
end
function wrap!(mod,ex,label,args)
 saved=deepcopy(ex);name=Main.signature(saved).args[1];new=Symbol("_cost_saved_",name)
 Main.signature(saved).args[1]=new;@assert saved.args[2]==ex.args[2];Core.eval(mod,saved)
 argname(x)=x isa Symbol ? x : x isa Expr&&x.head in (:(::),:(=),:kw) ? argname(x.args[1]) : error("unsupported profile argument: $x")
 args=map(argname,Main.signature(ex).args[2:end])
 call=Expr(:call,new,args...)
 ex.args[2]=quote
  if !Main.CostProfile.ACTIVE[];return $call;end
  measured=@timed $call
  Main.CostProfile.record($label,measured)
  measured.value
 end
 Core.eval(mod,ex)
end
function install!()
 p=@__DIR__;C=Main.ChainFT
 # Capture numerical body is the unchanged original. Work counters are off.
 ex=function_expr(joinpath(p,"joint.jl"),"capture!");Main.signature(ex).args[1]=:_exact_saved_capture!
 wrap!(C,ex,"capture",[:f,:rhs,:order])
 ex=function_expr(joinpath(p,"cache.jl"),"JointCache")
 wrap!(C,ex,"joint_construct",[:T,:n,:enabled])
 wrap!(C,function_expr(joinpath(p,"sparse-quality.jl"),"transformation_quality!"),"quality",[:c,:f,:k,:policy])
 # Admission definition is installed through an inverse-checked AST clone.
 ex=function_expr(joinpath(p,"joint.jl"),"eligibility!")
 Main.signature(ex).args[1]=:_exact_original_admission!;push!(Main.signature(ex).args,:prepared_source)
 ex=Main.BtranReuse.rewrite(ex,:(f.spike),:prepared_source)
 wrap!(C,ex,"admission_including_quality",[:f,:direction,:pivot,:k,:prepared_source])
 if isdefined(Main,:ReuseSlim)&&Main.ReuseSlim.ENABLED&&Main.ReuseSlim.ROW_CERT
  wrap!(Main.ReuseSlim,function_expr(joinpath(p,"reuse-slim.jl"),"row_certificate!"),"certificate",[:f,:d,:pivot,:k,:source,:rhs_from_admission])
 else
  wrap!(Main.BtranReuse,function_expr(joinpath(p,"btran-exact.jl"),"certificate!"),"certificate",[:f,:d,:pivot,:k,:source,:rhs_from_admission])
 end
 # Snapshot actual installed generated kernels by instrumenting their ASTs.
 # The exact commit is reconstructed by its installer, and exposure is diagnostic.
 if isdefined(Main.BtranReuse,:COMMIT_AST)
  wrap!(C,deepcopy(Main.BtranReuse.COMMIT_AST[]),"certified_commit",[:cache,:f,:d,:pivot,:k,:prepared_source])
 end
 ex=deepcopy(Main.SPIKE_NATIVE[])
 wrap!(C,ex,"native_fallback",[:cache,:f,:d,:pivot,:k,:prepared_source])
 nothing
end
end
