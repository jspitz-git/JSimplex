include("load-current.jl");include("profile-route.jl");include("stage-clock.jl");SparseRoute.ENABLED[]=false;include(joinpath(K,"trace.jl"))
options(limit)=JS.SolverOptions(algorithm=:dual,pricing=:steepest_edge,basis_update=MODE_KIND,basis_refactorization=:native,refactorization_interval=240,simplex_strategy=:legacy,presolve=true,time_limit=Inf,iteration_limit=limit,verbose=false,log_level=Logging.Debug)
function main()
 @assert !SparseRoute.WORK&&!RowValues.AUDIT&&!PairFT.AUDIT&&Threads.nthreads()==BLAS.get_num_threads()==1
 input=joinpath(SUITE,"inputs/runtime.mps");problem=JS.read_mps(input)
 run(p,limit)=with_logger(NullLogger()) do
  JS._solve_diagnosed(p,JS.SimplexDiagnostics(observer=Trace.observer,kernel_timing=false);options=options(limit),relax_integrality=true)
 end
 for (label,p,limit) in (("afiro",JS.read_mps(joinpath(SUITE,"inputs/afiro.mps")),typemax(Int)),("input100",problem,100))
  r=run(p,limit);@assert label=="afiro" ? r.status==JS.OPTIMAL : r.status in (JS.OPTIMAL,JS.ITERATION_LIMIT)
 end
 fill!(FactoryCounts,0);ModeFailures[]=0;LastType[]=nothing;empty!(Certificate.SHAPES);Trace.reset!();StageClock.reset!();GC.gc()
 t=@timed run(problem,typemax(Int));StageClock.ACTIVE[]=false;r=t.value
 opts=options(typemax(Int));cert=get(Certificate.SHAPES,size(problem.A),[0,0,0])
 d=Dict{String,Any}("status"=>string(r.status),"message"=>r.message,"iterations"=>r.statistics.iterations,"refactorizations"=>r.statistics.refactorizations,"seconds"=>t.time,"compile_seconds"=>t.compile_time,"gc_seconds"=>t.gctime,"allocated_bytes"=>t.bytes,"allocations"=>Base.gc_alloc_count(t.gcstats),"peak_rss_bytes"=>Sys.maxrss(),"factory_counts"=>copy(FactoryCounts),"input_sha256"=>bytes2hex(open(sha256,input)),"numerical_options"=>repr(opts),"actual_factor_type"=>string(LastType[]),"backend_fallbacks"=>ModeFailures[],"original_certificate_last"=>cert[3]==1,"original_certificate_calls"=>cert[1],"original_certificate_true_calls"=>cert[2])
 if r.status==JS.OPTIMAL
  d["objective_bits"]=string(reinterpret(UInt64,r.objective_value),base=16);d["primal_sha256"]=bytes2hex(sha256(reinterpret(UInt8,r.primal)));d["original_primal_feasible"]=JS._original_primal_feasible(problem,r.primal,opts.primal_tolerance)
 end
 persist(joinpath(OUT,"profile-native.toml"),d)
 Trace.ACTIVE[]=false;!isnothing(Trace.LATEST[])&&Trace.checkpoint(Trace.LATEST[])
 d["events_sha256"]=bytes2hex(SHA.digest!(Trace.EVENTS[]));d["guard_results_sha256"]=bytes2hex(SHA.digest!(Trace.GUARDS[]));d["sampled_states_sha256"]=bytes2hex(SHA.digest!(Trace.STATES[]));d["guard_counts"]=copy(Trace.COUNTS);d["stage_clock"]=StageClock.report()
 old=TOML.parsefile(joinpath(SUITE,"../ft-support-full-solve/results/runtime-candidate-audit.toml"))
 keys=("status","message","iterations","refactorizations","factory_counts","input_sha256","numerical_options","actual_factor_type","objective_bits","primal_sha256","original_primal_feasible","original_certificate_last","original_certificate_calls","original_certificate_true_calls","events_sha256","guard_results_sha256","sampled_states_sha256","guard_counts")
 d["checks"]=Dict(k=>haskey(d,k)&&haskey(old,k)&&isequal(d[k],old[k]) for k in keys)
 persist(joinpath(OUT,"profile-native.toml"),d)
 @assert r.status==JS.OPTIMAL&&d["original_primal_feasible"]&&cert[2]>0&&cert[3]==1&&all(values(d["checks"]))
 println("NATIVE PROFILE PASSED ",t.time);flush(stdout)
end
try;Base.invokelatest(main)
catch error
 try;persist(joinpath(OUT,"profile-native.exception.toml"),Dict("error"=>sprint(showerror,error,catch_backtrace())));catch;end
 rethrow()
end
