include("load.jl")
include("select-proof.jl")
include("restore.jl")
using Test
function measure(f,s,d,variant,kind,reps)
 out=zeros(length(d.a))
 function call()
  if kind=="paired"
   variant=="reference" ? PairFT._af_saved_kernel!(out,s,f,d.a,d.b) : PairFT.kernel!(out,s,f,d.a,d.b)
  else
   rhs=kind=="entry" ? d.a : d.b
   variant=="reference" ? JS._af_saved_forward!(out,f,rhs,true) : JS.forward_solve!(out,f,rhs)
  end
 end
 call();expected=kind=="dse" ? d.oracle_b : d.oracle_a
 @assert isequal(out,expected)
 kind=="paired"&&(@assert isequal(s.tau,d.oracle_b))
 cold=length(ARGS)>1&&ARGS[2]=="cold_lower_proof"
 cold&&variant=="candidate"&&AdaptiveFtran.invalidate!(f)
 GC.gc();t=@timed for _ in 1:reps;call();end
 @assert isequal(out,expected)
 kind=="paired"&&(@assert isequal(s.tau,d.oracle_b))
 Dict("variant"=>variant,"kind"=>kind,"scope"=>cold ? "cold_lower_proof" : "warm","calls"=>reps,"seconds"=>t.time,"gc_seconds"=>t.gctime,"compile_seconds"=>t.compile_time,"recompile_seconds"=>t.recompile_time,"bytes"=>t.bytes,"allocations"=>Base.gc_alloc_count(t.gcstats))
end
function main()
 output=ARGS[1];@assert !isfile(output)
 prior=joinpath(@__DIR__,"../../ft-support-routing/results")
 entries=TOML.parsefile(joinpath(prior,"export.toml"))["states"]
 records=Dict{String,Any}[];checks=0
 @assert length(entries)==14
 for repeat in 1:2,entry in (repeat==1 ? entries : reverse(entries))
  @assert bytes2hex(open(sha256,entry["canonical"]))==entry["sha"]
  d=deserialize(entry["canonical"]);f=restore(d);g=restore(d);n=length(d.a)
  frames=repeat==1 ? (("reference",f),("candidate",g)) : (("candidate",g),("reference",f))
  for (variant,factor) in frames
   s=PairFT.State(n)
   for kind in ("entry","dse","paired")
    reps=AdaptiveFtran.AUDIT||(length(ARGS)>1&&ARGS[2]=="cold_lower_proof") ? 1 : 64
    row=measure(factor,s,d,variant,kind,reps)
    push!(records,merge(row,Dict("repeat"=>repeat,"state"=>entry["state"],"iteration"=>entry["iteration"],"dimension"=>n,"age"=>entry["age"],"exact"=>true)));checks+=1
   end
  end
  persist(output,Dict("passed"=>false,"in_progress"=>true,"states_completed"=>length(records),"records"=>records))
 end
 persist(output,Dict("passed"=>true,"no_LP_solve"=>true,"checks"=>checks,"stored_states"=>14,"proof_version"=>LOWER_PROOF_VERSION,"scope"=>"stored native arithmetic oracle, not whole-solve reference/candidate timing","records"=>records,"adaptive"=>AdaptiveFtran.report(),"peak_rss_bytes"=>Sys.maxrss()))
 println("REPLAY passed ",checks," blocks")
end
Base.invokelatest(main)
