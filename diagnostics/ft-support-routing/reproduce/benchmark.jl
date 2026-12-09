include("load-current.jl");include("route.jl");include("test-helpers.jl")
function batch!(out,f,rhs,cold,reps)
 for _ in 1:reps
  cold&&SparseRoute.invalidate!(f)
  JS.transpose_solve!(out,f,rhs)
 end
 nothing
end
function main()
 @assert !SparseRoute.WORK&&Threads.nthreads()==BLAS.get_num_threads()==1
 @assert TOML.parsefile(joinpath(OUT,"validation.toml"))["passed"]
 entries=TOML.parsefile(joinpath(OUT,"export.toml"))["states"];reports=Dict{String,Any}[]
 for repeat in 1:2
  for entry in (repeat==1 ? entries : reverse(entries))
   @assert bytes2hex(open(sha256,entry["canonical"]))==entry["sha"]
   d=deserialize(entry["canonical"])
   for scope in (repeat==1 ? ("resident","cold_metadata") : ("cold_metadata","resident"))
    for arm in (repeat==1 ? ("reference","candidate") : ("candidate","reference"))
     f=initialized!(restore(d));before=numeric_digest(f);n=length(d.unit);out=zeros(n)
     rhs=JS._unit_transpose_rhs(f,d.unit,d.unit_row);SparseRoute.ENABLED[]=arm=="candidate"
     cold=scope=="cold_metadata";reps=cold ? 48 : 384
     batch!(out,f,rhs,cold,4) # compile and first-use outside both scopes
     @assert isequal(out,d.oracle_unit)
     GC.gc()
     t=@timed batch!(out,f,rhs,cold,reps)
     @assert isequal(out,d.oracle_unit)&&before==numeric_digest(f)&&expected_factor(f)
     @assert isempty(SparseRoute.COUNTS)
     c=get(SparseRoute.STATES,f,nothing)
     memory=isnothing(c) ? 0 : SparseRoute.payload(c)
     push!(reports,Dict("state"=>entry["state"],"iteration"=>entry["iteration"],"age"=>entry["age"],"repeat"=>repeat,"scope"=>scope,"arm"=>arm,"calls"=>reps,"seconds"=>t.time,"gc_seconds"=>t.gctime,"compile_seconds"=>t.compile_time,"recompile_seconds"=>t.recompile_time,"allocations"=>Base.gc_alloc_count(t.gcstats),"bytes"=>t.bytes,"peak_rss_bytes"=>Sys.maxrss(),"owned_metadata_bytes"=>memory,"exact_output"=>true,"factor_unchanged"=>true,"mode_native_direct"=>expected_factor(f)))
     println("TIMED ",entry["state"]," ",scope," ",repeat," ",arm," ",1e3*t.time/reps," ms");flush(stdout)
     persist(joinpath(OUT,"benchmark-progress.toml"),Dict("complete"=>false,"records"=>reports))
    end
   end
  end
 end
 GC.gc();GC.gc()
 persist(joinpath(OUT,"benchmark.toml"),Dict("passed"=>true,"records"=>reports,"no_lp_solve"=>true,"work_counters"=>false,"scope_note"=>"Whole public unit BTRAN with original capture/history/lower/scaling and all prototype route costs. Cold metadata includes invalidation and lower-index rebuild, excludes LU/refactorization and factor restoration. Equal-state replay weights, not whole solver speedup.","weak_entries_after_gc"=>length(SparseRoute.STATES)))
end
Base.invokelatest(main)
