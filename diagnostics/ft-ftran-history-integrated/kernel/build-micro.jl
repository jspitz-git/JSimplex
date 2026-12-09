const ARM="prototype"
include("load.jl")
using Test
function run_case(T,n,dense)
 f=ChainFT.Factor(spdiagm(0=>ones(T,n)))
 U=dense ? sparse(triu(fill(T(.125),n,n))) : spdiagm(0=>ones(T,n),1=>fill(T(.125),n-1),5=>fill(T(.25),n-5),17=>fill(T(-.125),n-17))
 for j in 1:n
  c=f.upper[j];empty!(c.indices);empty!(c.values)
  for k in U.colptr[j]:U.colptr[j+1]-1;push!(c.indices,U.rowval[k]);push!(c.values,U.nzval[k]);end
 end
 ChainFT.build_index!(f);@test RowValues.exact(f)
 for _ in 1:3;ChainFT.build_index!(f);end
 GC.gc()
 t=@timed for _ in 1:20;ChainFT.build_index!(f);end
 @test RowValues.exact(f)
 Dict("type"=>string(T),"dimension"=>n,"dense"=>dense,"rebuilds"=>20,
 "seconds"=>t.time,"compile_seconds"=>t.compile_time,"gc_seconds"=>t.gctime,"bytes"=>t.bytes,
 "allocations"=>Base.gc_alloc_count(t.gcstats),"live_items"=>sum(length,f.values_cache.values;init=0),
 "capacity_items"=>sum(v->length(getfield(v,:ref).mem),f.values_cache.values;init=0),"cache_bytes"=>Base.summarysize(f.values_cache))
end
function main()
 @assert Threads.nthreads()==BLAS.get_num_threads()==1&&!ChainFT.AUDIT_WORK&&!RowValues.AUDIT
 d=[run_case(T,n,dense) for (T,n,dense) in ((Float32,256,false),(Float32,256,true),(Float64,2048,false),(Float64,256,true))]
 persist(ARGS[1],Dict("exact_build"=>RowValues.EXACT_BUILD,"rows"=>d,"scope"=>"20 builds with reused original ID-row buffers; synthetic, not whole refactor/solve"))
end
Base.invokelatest(main)
