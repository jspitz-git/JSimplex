include("load-current.jl");include("route.jl");include("test-helpers.jl")
function batchfresh!(out,f,rhs,reps)
 for _ in 1:reps
  delete!(SparseRoute.STATES,f) # charged in both arms; first/new factor metadata
  JS.transpose_solve!(out,f,rhs)
 end
 nothing
end
function main()
 @assert !SparseRoute.WORK&&Threads.nthreads()==BLAS.get_num_threads()==1
 entries=TOML.parsefile(joinpath(OUT,"export.toml"))["states"];records=Dict{String,Any}[]
 for repeat in 1:2,entry in (repeat==1 ? entries : reverse(entries)),arm in (repeat==1 ? ("reference","candidate") : ("candidate","reference"))
  @assert bytes2hex(open(sha256,entry["canonical"]))==entry["sha"]
  d=deserialize(entry["canonical"]);f=initialized!(restore(d));before=numeric_digest(f)
  out=zeros(length(d.unit));rhs=JS._unit_transpose_rhs(f,d.unit,d.unit_row)
  SparseRoute.ENABLED[]=arm=="candidate";batchfresh!(out,f,rhs,4);GC.gc();reps=48
  t=@timed batchfresh!(out,f,rhs,reps)
  @assert isequal(out,d.oracle_unit)&&before==numeric_digest(f)&&expected_factor(f)&&isempty(SparseRoute.COUNTS)
  push!(records,Dict("state"=>entry["state"],"repeat"=>repeat,"arm"=>arm,"calls"=>reps,"scope"=>"fresh_metadata","seconds"=>t.time,"gc_seconds"=>t.gctime,"compile_seconds"=>t.compile_time,"recompile_seconds"=>t.recompile_time,"allocations"=>Base.gc_alloc_count(t.gcstats),"bytes"=>t.bytes,"peak_rss_bytes"=>Sys.maxrss(),"exact_output"=>true,"factor_unchanged"=>true,"mode_native_direct"=>true))
  println("FIRSTUSE ",entry["state"]," ",repeat," ",arm," ",1e3*t.time/reps);flush(stdout)
 end
 persist(joinpath(OUT,"first-use.toml"),Dict("passed"=>true,"records"=>records,"no_lp_solve"=>true,"work_counters"=>false,"scope_note"=>"Whole unit BTRAN including new queues/masks/context/lower graph. Removing previous context charged in both arms; factor reconstruction/LU outside. Repeated first-use setup replay, not full-solver timing."))
end
Base.invokelatest(main)
