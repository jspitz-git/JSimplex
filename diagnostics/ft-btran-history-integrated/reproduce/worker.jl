const VARIANT,MODE,PROBLEM,OUTPUT,REP=ARGS
const ARM="prototype"
const IS_AUDIT=MODE=="audit"
const IS_PROFILE=false
@assert VARIANT in ("reference","candidate") && MODE in ("audit","plain")
@assert get(ENV,"FT_ROW_CANDIDATE","0")=="1"
const IS_CANDIDATE=true # both share latest optimized BTRAN FT; route is the sole arm difference
const KERNEL_DIR=joinpath(@__DIR__,"../kernel")
const K=KERNEL_DIR
load_kernel(name)=Base.include(Main,joinpath(KERNEL_DIR,name))
load_kernel("load.jl");install!()
load_kernel("pair.jl");load_kernel("light.jl")
load_kernel("spike.jl");install_spike!()
load_kernel("fused-build.jl");FusedBuild.install!()
IS_CANDIDATE&&load_kernel("btran-exact.jl")
IS_CANDIDATE&&Base.invokelatest(()->BtranReuse.install!())
IS_CANDIDATE&&load_kernel("reuse-slim.jl")
IS_CANDIDATE&&Base.invokelatest(()->ReuseSlim.install!())
const ROUTE_PATH=joinpath(@__DIR__,"route.jl")
include(ROUTE_PATH);SparseRoute.ENABLED[]=true
include("select-proof.jl")
include("install-layout.jl")
IS_AUDIT&&include("oracle.jl")
IS_AUDIT&&load_kernel("trace.jl")
function joint_memory(f)
 c=f.joint;arrays=Any[c.row,c.mu,c.rhs,c.indices]
 append!(arrays,[getfield(c.quality,n) for n in fieldnames(typeof(c.quality))])
 cap(v)=length(getfield(v,:ref).mem)*sizeof(eltype(v))
 Dict("joint_logical_payload_bytes"=>sum(sizeof,arrays;init=0),"joint_capacity_bytes"=>sum(cap,arrays;init=0),"joint_reachable_bytes"=>Base.summarysize(c),"affected_capacity_bytes"=>cap(f.affected),"support_capacity_bytes"=>cap(f.support))
end
empty_overlay()=Dict("enabled"=>false,"audit"=>IS_AUDIT,"counts"=>Dict{String,Int}(),"source_checks"=>Dict{String,Bool}(),"samples"=>Dict[])
btran_report()=IS_CANDIDATE ? BtranReuse.report() : empty_overlay()
slim_report()=IS_CANDIDATE ? ReuseSlim.report() : empty_overlay()

const FT_REFACTOR_INTERVAL = parse(Int, get(ENV, "FT_REFACTOR_INTERVAL", "240"))
@assert FT_REFACTOR_INTERVAL > 0

options(limit)=JS.SolverOptions(algorithm=:dual,pricing=:steepest_edge,basis_update=MODE_KIND,basis_refactorization=:native,
 refactorization_interval=FT_REFACTOR_INTERVAL,simplex_strategy=:legacy,presolve=true,time_limit=Inf,iteration_limit=limit,verbose=false,log_level=Logging.Debug)
function main()
 @assert Threads.nthreads()==BLAS.get_num_threads()==1 && !isfile(OUTPUT)
 @assert ChainFT.AUDIT_WORK==(IS_AUDIT&&IS_CANDIDATE)
 MODE=="plain"&&@assert !isdefined(Main,:Trace)&&!isdefined(Main,:Meter)&&!isdefined(Main,:FullOracle)&&!isdefined(Main,:StageClock)
 @assert SparseRoute.WORK==IS_AUDIT && SparseRoute.ENABLED[]
 @assert RowValues.AUDIT==IS_AUDIT
 @assert RowValues.EXACT_BUILD && ORDER_OPTIMIZED
 @assert PairFT.ENABLED && PairFT.AUDIT==IS_AUDIT
 @assert SpikeDirect.ENABLED && SpikeDirect.AUDIT==IS_AUDIT
 @assert FusedBuild.ENABLED && FusedBuild.AUDIT==IS_AUDIT
 @assert isdefined(Main,:BtranReuse)==IS_CANDIDATE && isdefined(Main,:ReuseSlim)==IS_CANDIDATE
 if IS_CANDIDATE
  @assert BtranReuse.ENABLED && BtranReuse.AUDIT==IS_AUDIT && ReuseSlim.ENABLED && !ReuseSlim.ROW_CERT
 end
 @assert (get(ENV,"FT_BTRAN_EXACT","")=="1")==IS_CANDIDATE
 @assert (get(ENV,"FT_BTRAN_SLIM","")=="1")==IS_CANDIDATE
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
 IS_AUDIT&&(Trace.reset!();FullOracle.reset!())
 SparseRoute.reset!();AdaptiveFtran.reset!();PackedPair.reset!();CapturePermutation.reset!();GroupedHistory.reset!()
 RowValues.reset!();PairFT.reset!();SpikeDirect.reset!();FusedBuild.reset!();IS_CANDIDATE&&(BtranReuse.reset!();ReuseSlim.reset!());empty!(ChainFT.COUNTS)
 GC.gc();println("START ",VARIANT," ",MODE," ",PROBLEM," repeat=",REP);flush(stdout)
 t=@timed with_logger(NullLogger()) do
  IS_AUDIT ? JS._solve_diagnosed(problem,JS.SimplexDiagnostics(observer=Trace.observer,kernel_timing=false);options=options(typemax(Int)),relax_integrality=true) : JS.solve(problem;options=options(typemax(Int)),relax_integrality=true)
 end
 r=t.value;cert=get(Certificate.SHAPES,size(problem.A),[0,0,0]);opts=options(typemax(Int))
 d=Dict{String,Any}("arm"=>ARM,"variant"=>VARIANT,"mode"=>MODE,"problem"=>PROBLEM,"repeat"=>parse(Int,REP),"seconds"=>t.time,"compile_seconds"=>t.compile_time,"recompile_seconds"=>t.recompile_time,
 "gc_seconds"=>t.gctime,"allocated_bytes"=>t.bytes,"allocations"=>Base.gc_alloc_count(t.gcstats),"peak_rss_bytes"=>Sys.maxrss(),"warmup_seconds"=>warm,
 "status"=>string(r.status),"message"=>r.message,"iterations"=>r.statistics.iterations,"refactorizations"=>r.statistics.refactorizations,"factory_counts"=>copy(FactoryCounts),
 "input_sha256"=>bytes2hex(open(sha256,input)),"numerical_options"=>repr(opts),"core_options"=>Dict(string(k)=>repr(getfield(opts,k)) for k in fieldnames(typeof(opts)) if k!==:basis_update),
 "basis_update"=>string(MODE_KIND),"backend_fallbacks"=>(ModeFailures[]==0&&!isnothing(LastType[]) ? 0 : -1),"mode_failures"=>ModeFailures[],"actual_factor_type"=>string(LastType[]),
 "implementation"=>"adaptive-FTRAN-on-latest-directFT","kernel_lineage"=>basename(KERNEL_DIR),"btran_overlay_loaded"=>isdefined(Main,:BtranReuse),"slim_overlay_loaded"=>isdefined(Main,:ReuseSlim),"prototype_sources_loaded"=>true,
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
   IS_CANDIDATE&&BtranReuse.finish!(f);d["btran_memory"]=joint_memory(f)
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
 d["sparse_route"]=Dict("enabled"=>SparseRoute.ENABLED[],"version"=>"candidate","source_checks"=>(isdefined(SparseRoute,:SOURCE_CHECKS) ? copy(SparseRoute.SOURCE_CHECKS) : Dict{String,Bool}()),"work_instrumented"=>SparseRoute.WORK,"counts"=>copy(SparseRoute.COUNTS))
 if IS_AUDIT
  !isnothing(Trace.LATEST[])&&FullOracle.sample!(Trace.LATEST[].factorization,"end")
  FullOracle.ACTIVE[]=false;d["unit_btran_oracle"]=FullOracle.report()
 end
 d["capture_permutation"]=CapturePermutation.report()
 d["grouped_history"]=GroupedHistory.report()
 d["lower_proof_version"]=LOWER_PROOF_VERSION
 d["lower_proof_source_checks"]=copy(LOWER_PROOF_SOURCE_CHECKS)
 d["adaptive_ftran"]=AdaptiveFtran.report()
 d["paired_rhs_layout"]=PackedPair.report(PAIR_LAYOUT_INTERLEAVED)
 d["reuse_slim"]=slim_report()
 d["btran"]=btran_report();d["joint_work"]=Dict(string(k)=>v for (k,v) in ChainFT.COUNTS)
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
 try
  persist(OUTPUT*".exception.toml",Dict("error"=>sprint(showerror,worker_error,catch_backtrace()),"factory_counts"=>copy(FactoryCounts),"mode_failures"=>ModeFailures[],"spike"=>SpikeDirect.report(),"fused_build"=>FusedBuild.report(),"btran"=>btran_report(),"paired_ftran"=>PairFT.report(),"route_counts"=>copy(SparseRoute.COUNTS)))
 catch report_error
  println(stderr,"Exception report failed independently: ",sprint(showerror,report_error))
 end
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
