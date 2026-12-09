# Replay does not run an LP solve and is not a whole-solver benchmark.
const ARM="prototype"
include("load.jl");install!();include("pair.jl")
using Test
function separate!(x,y,f,a,b)
 JS.forward_solve!(x,f,a);JS._ordinary_forward_solve!(y,f,b);nothing
end
function together!(x,y,s,f,a,b)
 PairFT.kernel!(x,s,f,a,b)
 JS._invalidate_prepared_destination!(f,y);JS._invalidate_prepared_destination!(f,y)
 JS._begin_prepared_spike!(f,y);copyto!(y,s.tau);nothing
end
function main()
 results=Dict{String,Any}[]
 paths=sort(filter(p->occursin(r"state-\d+\.bin$",p),readdir(OUT;join=true)))
 audit=TOML.parsefile(joinpath(OUT,"runtime-candidate-audit.toml"))
 @assert length(paths)==length(audit["paired_ftran"]["samples"])>=10
 for path in paths
  data=deserialize(path);f=data.f;g=deepcopy(f);a=data.a;b=data.b;n=length(a)
  x=zeros(n);y=zeros(n);xr=zeros(n);yr=zeros(n);s=PairFT.State(n)
  separate!(xr,yr,g,a,b);together!(x,y,s,f,a,b)
  @assert isequal(x,xr)&&isequal(y,yr)
  @assert f.row_cache.prepared.next==g.row_cache.prepared.next
  separate!(xr,yr,g,a,b);together!(x,y,s,f,a,b)
  rows=Dict{String,Any}[];reps=30
  for (repeat,order) in ((1,(:separate,:paired)),(2,(:paired,:separate)))
   for mode in order
    GC.gc()
    t=@timed for _ in 1:reps
     mode===:paired ? together!(x,y,s,f,a,b) : separate!(xr,yr,g,a,b)
    end
    @assert isequal(x,xr)&&isequal(y,yr)
    push!(rows,Dict("repeat"=>repeat,"mode"=>string(mode),"calls"=>reps,"seconds"=>t.time,"gc_seconds"=>t.gctime,"compile_seconds"=>t.compile_time,"bytes"=>t.bytes,"allocations"=>Base.gc_alloc_count(t.gcstats)))
   end
  end
  push!(results,Dict("state"=>basename(path),"dimension"=>n,"age"=>length(f.updates),"lower_nnz"=>length(f.base.lower.nzval),"upper_stored"=>sum(length(c.indices) for c in f.upper;init=0),"row_operations"=>length(f.row_cache.operations),"extra_plain_numeric_bytes"=>16n,"rows"=>rows))
 end
 persist(joinpath(OUT,"replay.toml"),Dict("passed"=>true,"states"=>results,"julia_threads"=>Threads.nthreads(),"blas_threads"=>BLAS.get_num_threads(),"peak_rss_bytes"=>Sys.maxrss(),"scope"=>"two FTRANs incl prepared cache schedule/copy; no solve; raw paired kernel, no workspace lookup"))
end
main()
