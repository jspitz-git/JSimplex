const VARIANT,MODE,PROBLEM,OUTPUT,REP=ARGS
const ARM="prototype"
const IS_AUDIT=MODE=="audit"
const IS_PROFILE=MODE=="profile"
@assert VARIANT in ("reference","candidate") && MODE in ("audit","plain","profile")
@assert get(ENV,"FT_ROW_CANDIDATE","0")=="1"
include("load.jl");install!()
include("pair.jl");include("light.jl")
include("spike.jl");install_spike!()
include("fused-build.jl");FusedBuild.install!()
include("btran-exact.jl");BtranReuse.install!()
isfile(joinpath(@__DIR__,"reuse-slim.jl"))&&(include("reuse-slim.jl");ReuseSlim.install!())
IS_PROFILE&&(include("cost-profile.jl");CostProfile.install!())
IS_AUDIT&&include("trace.jl")
options(limit)=JS.SolverOptions(algorithm=:dual,pricing=:steepest_edge,basis_update=MODE_KIND,basis_refactorization=:native,
 refactorization_interval=240,simplex_strategy=:legacy,presolve=true,time_limit=Inf,iteration_limit=limit,verbose=false,log_level=Logging.Debug)
function main()
 @assert Threads.nthreads()==BLAS.get_num_threads()==1 && !isfile(OUTPUT)
 @assert ChainFT.AUDIT_WORK==IS_AUDIT
 MODE=="plain"&&@assert !isdefined(Main,:Trace)&&!isdefined(Main,:Meter)
 @assert RowValues.AUDIT==IS_AUDIT
 @assert RowValues.EXACT_BUILD && ORDER_OPTIMIZED
 @assert PairFT.ENABLED && PairFT.AUDIT==IS_AUDIT
 @assert SpikeDirect.ENABLED && SpikeDirect.AUDIT==IS_AUDIT
 @assert FusedBuild.ENABLED && FusedBuild.AUDIT==IS_AUDIT
 @assert BtranReuse.ENABLED && BtranReuse.AUDIT==IS_AUDIT
 input=joinpath(SUITE,"inputs",PROBLEM*".mps");problem=JS.read_mps(input)
 warm=@elapsed with_logger(NullLogger()) do
  for (label,model,limit) in (("afiro_full",JS.read_mps(joinpath(SUITE,"inputs/afiro.mps")),typemax(Int)),("input_100",problem,100))
   r=JS.solve(model;options=options(limit),relax_integrality=true)
   allowed=label=="afiro_full" ? r.status==JS.OPTIMAL : r.status in (JS.OPTIMAL,JS.ITERATION_LIMIT)
   if !allowed
    persist(OUTPUT*".warmup-failure.toml",Dict("stage"=>label,"status"=>string(r.status),"message"=>r.message,"iterations"=>r.statistics.iterations));error("Unexpected warmup status; no full solve")
   end
  end
 end
 fill!(FactoryCounts,0);ModeFailures[]=0;LastType[]=nothing;empty!(Certificate.SHAPES)
 IS_AUDIT&&Trace.reset!()
 RowValues.reset!();PairFT.reset!();SpikeDirect.reset!();FusedBuild.reset!();BtranReuse.reset!();isdefined(Main,:ReuseSlim)&&ReuseSlim.reset!();empty!(ChainFT.COUNTS)
 IS_PROFILE&&CostProfile.reset!()
 GC.gc();println("START ",VARIANT," ",MODE," ",PROBLEM," repeat=",REP);flush(stdout)
 t=@timed with_logger(NullLogger()) do
  IS_AUDIT ? JS._solve_diagnosed(problem,JS.SimplexDiagnostics(observer=Trace.observer,kernel_timing=false);options=options(typemax(Int)),relax_integrality=true) : JS.solve(problem;options=options(typemax(Int)),relax_integrality=true)
 end
 r=t.value;cert=get(Certificate.SHAPES,size(problem.A),[0,0,0]);opts=options(typemax(Int))
 d=Dict{String,Any}("arm"=>ARM,"variant"=>VARIANT,"mode"=>MODE,"problem"=>PROBLEM,"repeat"=>parse(Int,REP),"seconds"=>t.time,"compile_seconds"=>t.compile_time,
 "gc_seconds"=>t.gctime,"allocated_bytes"=>t.bytes,"allocations"=>Base.gc_alloc_count(t.gcstats),"peak_rss_bytes"=>Sys.maxrss(),"warmup_seconds"=>warm,
 "status"=>string(r.status),"message"=>r.message,"iterations"=>r.statistics.iterations,"refactorizations"=>r.statistics.refactorizations,"factory_counts"=>copy(FactoryCounts),
 "input_sha256"=>bytes2hex(open(sha256,input)),"numerical_options"=>repr(opts),"core_options"=>Dict(string(k)=>repr(getfield(opts,k)) for k in fieldnames(typeof(opts)) if k!==:basis_update),
 "basis_update"=>string(MODE_KIND),"backend_fallbacks"=>(ModeFailures[]==0&&!isnothing(LastType[]) ? 0 : -1),"mode_failures"=>ModeFailures[],"actual_factor_type"=>string(LastType[]),
 "implementation"=>"direct-FT-exact-BTRAN-U-update","prototype_sources_loaded"=>true,
 "julia"=>string(VERSION),"architecture"=>string(Sys.ARCH),"blas"=>string(BLAS.get_config()),"julia_threads"=>Threads.nthreads(),"blas_threads"=>BLAS.get_num_threads(),
 "original_certificate_calls"=>cert[1],"original_certificate_true_calls"=>cert[2],"original_certificate_last"=>cert[3]==1,"production_edits"=>false,"timed_audit"=>IS_AUDIT,"ast_body_checks"=>copy(BODY_CHECKS),
 "row_source_inverses"=>copy(ROW_INVERSES),"oracle_active"=>RowValues.AUDIT,"cache_exact_build"=>RowValues.EXACT_BUILD,"order_unboxed"=>ORDER_OPTIMIZED,"order_source_checks"=>copy(ORDER_SOURCE_CHECKS))
 if r.status==JS.OPTIMAL
  d["objective"]=r.objective_value;d["objective_bits"]=string(reinterpret(UInt64,r.objective_value),base=16)
  d["primal_sha256"]=bytes2hex(sha256(reinterpret(UInt8,r.primal)))
  d["original_primal_feasible"]=JS._original_primal_feasible(problem,r.primal,opts.primal_tolerance)
 end
 # Preserve numeric outcome before diagnostic postprocessing or acceptance.
 persist(OUTPUT,d)
 if IS_AUDIT
  Trace.ACTIVE[]=false
  if !isnothing(Trace.LATEST[])
   w=Trace.LATEST[];Trace.checkpoint(w);f=w.factorization
   BtranReuse.finish!(f);d["btran_memory"]=BtranReuse.memory(f)
   d["memory"]=Dict("dimension"=>length(f.work),"factor_julia_reachable_bytes"=>Base.summarysize(f),"incidence_julia_reachable_bytes"=>Base.summarysize(f.row_columns))
   begin
    @assert RowValues.exact(f);RowValues.sample!(f,:end)
    d["cache_memory_samples"]=copy(RowValues.SAMPLES)
    d["oracle_reads"]=RowValues.READS[];d["fallback_rows"]=RowValues.FALLBACK_ROWS[]
    d["invalidations"]=Dict(string(k)=>v for (k,v) in RowValues.INVALIDATIONS)
   end
  end
  d["events_sha256"]=bytes2hex(SHA.digest!(Trace.EVENTS[]));d["guard_results_sha256"]=bytes2hex(SHA.digest!(Trace.GUARDS[]));d["sampled_states_sha256"]=bytes2hex(SHA.digest!(Trace.STATES[]));d["guard_counts"]=copy(Trace.COUNTS)
 end
 d["light_handoff"]=true
 IS_PROFILE&&(d["cost_profile"]=CostProfile.report())
 isdefined(Main,:ReuseSlim)&&(d["reuse_slim"]=ReuseSlim.report())
 d["btran"]=BtranReuse.report();d["joint_work"]=Dict(string(k)=>v for (k,v) in ChainFT.COUNTS)
 d["fused_build"]=FusedBuild.report();d["fused_source_checks"]=copy(FusedBuild.SOURCE_CHECKS)
 d["spike"]=SpikeDirect.report();d["spike_source_checks"]=copy(SPIKE_SOURCE_CHECKS)
 d["paired_ftran"]=PairFT.report();d["pair_source_checks"]=copy(PAIR_SOURCE_CHECKS)
 persist(OUTPUT,d)
 @assert r.status==JS.OPTIMAL && d["original_primal_feasible"]
 @assert cert[2]>0 && cert[3]==1 && ModeFailures[]==0 && FactoryCounts[1]>0 && !isnothing(LastType[])
 @assert all(values(BODY_CHECKS))
 println("FINISHED ",VARIANT," ",r.status," iter=",r.statistics.iterations," seconds=",t.time);flush(stdout)
end
try;Base.invokelatest(main)
catch worker_error
 persist(OUTPUT*".exception.toml",Dict("error"=>sprint(showerror,worker_error,catch_backtrace()),"factory_counts"=>copy(FactoryCounts),"mode_failures"=>ModeFailures[],"spike"=>SpikeDirect.report(),"fused_build"=>FusedBuild.report(),"btran"=>BtranReuse.report(),"paired_ftran"=>PairFT.report()))
 if IS_AUDIT && !isnothing(Trace.LATEST[])
  try
   w=Trace.LATEST[]
   persist(OUTPUT*".partial-audit.toml",Dict("not_a_solution"=>true,"iteration"=>w.iterations,"problem_rows"=>size(w.problem.A,1),"guard_counts"=>copy(Trace.COUNTS),"spike"=>SpikeDirect.report()))
  catch salvage_error
   println(stderr,"Independent partial evidence salvage failed: ",sprint(showerror,salvage_error))
  end
 end
 rethrow()
end
