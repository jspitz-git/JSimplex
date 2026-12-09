const ARM,MODE,PROBLEM,OUTPUT,REP=ARGS
@assert ARM in ("prototype","ft","hh") && MODE in ("audit","benchmark")
include("install.jl");install!()
MODE=="audit"&&include("trace.jl")
options(limit)=JS.SolverOptions(algorithm=:dual,pricing=:steepest_edge,basis_update=MODE_KIND,basis_refactorization=:native,
 refactorization_interval=240,simplex_strategy=:legacy,presolve=true,time_limit=Inf,iteration_limit=limit,verbose=false,log_level=Logging.Debug)
function main()
 @assert Threads.nthreads()==BLAS.get_num_threads()==1 && !isfile(OUTPUT)
 MODE=="benchmark"&&@assert !isdefined(Main,:Trace)
 ARM!="prototype"&&@assert !isdefined(JS,:TrialLowerBackend) && !isdefined(Main,:ChainFT)
 input=joinpath(SUITE,"inputs",PROBLEM*".mps");problem=JS.read_mps(input)
 warm=@elapsed with_logger(NullLogger()) do
  for (label,model,limit) in (("afiro_full",JS.read_mps(joinpath(SUITE,"inputs/afiro.mps")),typemax(Int)),("input_100",problem,100))
   a=JS.solve(model;options=options(limit),relax_integrality=true)
   allowed=label=="afiro_full" ? a.status==JS.OPTIMAL : a.status in (JS.OPTIMAL,JS.ITERATION_LIMIT)
   if !allowed
    persist(OUTPUT*".warmup-failure.toml",Dict("stage"=>label,"status"=>string(a.status),"message"=>a.message,"iterations"=>a.statistics.iterations));error("Unexpected warmup status")
   end
  end
 end
 fill!(FactoryCounts,0);ModeFailures[]=0;LastType[]=nothing;empty!(Certificate.SHAPES)
 MODE=="audit"&&Trace.reset!()
 GC.gc();println("START ",ARM," ",MODE," ",PROBLEM," repeat=",REP);flush(stdout)
 t=@timed with_logger(NullLogger()) do
  MODE=="audit" ? JS._solve_diagnosed(problem,JS.SimplexDiagnostics(observer=Trace.observer,kernel_timing=false);options=options(typemax(Int)),relax_integrality=true) : JS.solve(problem;options=options(typemax(Int)),relax_integrality=true)
 end
 r=t.value;cert=get(Certificate.SHAPES,size(problem.A),[0,0,0]);opts=options(typemax(Int))
 d=Dict{String,Any}("arm"=>ARM,"mode"=>MODE,"problem"=>PROBLEM,"repeat"=>parse(Int,REP),"seconds"=>t.time,"compile_seconds"=>t.compile_time,
 "gc_seconds"=>t.gctime,"allocated_bytes"=>t.bytes,"allocations"=>Base.gc_alloc_count(t.gcstats),"peak_rss_bytes"=>Sys.maxrss(),"warmup_seconds"=>warm,
 "status"=>string(r.status),"message"=>r.message,"iterations"=>r.statistics.iterations,"refactorizations"=>r.statistics.refactorizations,"factory_counts"=>copy(FactoryCounts),
 "input_sha256"=>bytes2hex(open(sha256,input)),"numerical_options"=>repr(opts),"core_options"=>Dict(string(k)=>repr(getfield(opts,k)) for k in fieldnames(typeof(opts)) if k!==:basis_update),
 "basis_update"=>string(MODE_KIND),"backend_fallbacks"=>(ModeFailures[]==0&&!isnothing(LastType[]) ? 0 : -1),"mode_failures"=>ModeFailures[],"actual_factor_type"=>string(LastType[]),
 "implementation"=>(ARM=="prototype" ? "common-direct-FT-prototype-no-sharing" : "production-"*ARM),"production_prototype_sources_absent"=>(ARM!="prototype" && !isdefined(JS,:TrialLowerBackend)&&!isdefined(Main,:ChainFT)),"prototype_sources_loaded"=>(isdefined(JS,:TrialLowerBackend)||isdefined(Main,:ChainFT)),
 "julia"=>string(VERSION),"architecture"=>string(Sys.ARCH),"blas"=>string(BLAS.get_config()),"julia_threads"=>Threads.nthreads(),"blas_threads"=>BLAS.get_num_threads(),
 "original_certificate_calls"=>cert[1],"original_certificate_true_calls"=>cert[2],"original_certificate_last"=>cert[3]==1,"production_edits"=>false,"timed_audit"=>MODE=="audit","ast_body_checks"=>copy(BODY_CHECKS))
 d["certificate_shapes"]=[Dict("rows"=>k[1],"columns"=>k[2],"calls"=>v[1],"true_calls"=>v[2],"last"=>v[3]) for (k,v) in Certificate.SHAPES]
 if r.status==JS.OPTIMAL
  d["objective"]=r.objective_value;d["objective_bits"]=string(reinterpret(UInt64,r.objective_value),base=16)
  d["primal_sha256"]=bytes2hex(sha256(reinterpret(UInt8,r.primal)))
  d["original_primal_feasible"]=JS._original_primal_feasible(problem,r.primal,opts.primal_tolerance)
 end
 persist(OUTPUT,d)
 if MODE=="audit"
  Trace.ACTIVE[]=false
  if !isnothing(Trace.LATEST[])
   w=Trace.LATEST[];Trace.checkpoint(w);f=w.factorization
   d["memory"]=Dict("dimension"=>length(f.work),"factor_julia_reachable_bytes"=>Base.summarysize(f),"base_julia_reachable_bytes"=>Base.summarysize(f.base),"history_julia_reachable_bytes"=>Base.summarysize(f.updates))
   if hasproperty(f,:row_columns);d["memory"]["incidence_julia_reachable_bytes"]=Base.summarysize(f.row_columns);end
   d["memory_scope"]="Julia reachable graph only; UMFPACK C native heap is not fully counted; end snapshot, not peak"
  end
  d["events_sha256"]=bytes2hex(SHA.digest!(Trace.EVENTS[]));d["guard_results_sha256"]=bytes2hex(SHA.digest!(Trace.GUARDS[]));d["sampled_states_sha256"]=bytes2hex(SHA.digest!(Trace.STATES[]));d["guard_counts"]=copy(Trace.COUNTS)
  persist(OUTPUT,d)
 end
 @assert r.status==JS.OPTIMAL && d["original_primal_feasible"]
 @assert cert[2]>0 && cert[3]==1 && ModeFailures[]==0 && FactoryCounts[1]>0 && !isnothing(LastType[])
 @assert all(values(BODY_CHECKS))
 println("FINISHED ",ARM," ",r.status," iter=",r.statistics.iterations," seconds=",t.time);flush(stdout)
end
try;Base.invokelatest(main)
catch worker_error
 persist(OUTPUT*".exception.toml",Dict("error"=>sprint(showerror,worker_error,catch_backtrace()),"factory_counts"=>copy(FactoryCounts),"mode_failures"=>ModeFailures[]));rethrow()
end
