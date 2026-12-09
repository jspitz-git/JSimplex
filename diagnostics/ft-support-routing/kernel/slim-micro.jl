include("btran-unit.jl")
function certificate_loop(f,d,k,source,p,reps)
 accepted=0;last_reason=:unattempted
 for _ in 1:reps
  last_reason=BtranReuse.certificate!(f,d,p,k,source,false)
  accepted+=last_reason===:accepted
 end
 accepted,last_reason
end
function quality_loop(f,k,reps)
 c=f.joint;T=eltype(c.mu);quality=nothing
 for _ in 1:reps
  fill!(c.rhs,zero(T));c.rhs[k]=JS._upper_diagonal(f.upper[k],k)
  quality=ChainFT.transformation_quality!(c,f,k,T===Float32 ? ChainFT.POLICY32 : ChainFT.POLICY64)
 end
 quality
end
function refactor_loop(f,B,reps)
 for _ in 1:reps;JS.refactorize!(f,B);end
 nothing
end
function resources(t)
 Dict("seconds"=>t.time,"bytes"=>t.bytes,"allocations"=>Base.gc_alloc_count(t.gcstats),"gc_seconds"=>t.gctime,"compile_seconds"=>t.compile_time)
end
rows=Dict[]
@testset "focused sparse dense and early-rejection overhead measurements" begin
 for T in (Float32,Float64),dense in (false,true),kind in (:accepted,:multiplier_bits,:native_swap)
  n=128;U=dense ? triu(ones(T,n,n)) : Matrix{T}(I,n,n)*T(4)
  if !dense
   U[1,2]=one(T);U[2,n]=one(T)
   for i in 3:n-1;U[i,n]=one(T);end
  end
  f=fromU(U);column=copy(U[:,1]);column[n]+=T(.125)
  d,k,source,cache=capture_prepare(f,1,column)
  @test ChainFT._exact_original_admission!(f,d,1,k,source)===:accepted
  if kind===:multiplier_bits;f.joint.mu[2]=nextfloat(f.joint.mu[2]);end
  if kind===:native_swap
   ChainFT.cached_setvalue!(f.values_cache,f,2,1,T(2)*JS._upper_diagonal(f.upper[2],2))
  end
  expected=kind
  pre=certificate_loop(f,d,k,source,1,2);@test pre[2]===expected
  GC.gc();t=@timed certificate_loop(f,d,k,source,1,2000)
  @test t.value[2]===expected&&t.compile_time==0
  push!(rows,merge(resources(t),Dict("stage"=>"certificate","type"=>string(T),"dense"=>dense,"case"=>string(kind),"repetitions"=>2000,"result"=>string(t.value[2]),"accepted"=>t.value[1],"final_spike_sha"=>digest(f.joint.rhs))))
 end
 for T in (Float32,Float64),dense in (false,true)
  n=256;U=dense ? triu(ones(T,n,n)) : Matrix{T}(I,n,n)*T(4)
  if !dense;U[1,2]=one(T);U[2,n]=one(T);for i in 3:n-1;U[i,n]=one(T);end;end
  f=fromU(U);column=copy(U[:,1]);column[n]+=T(.125);d,k,source,cache=capture_prepare(f,1,column)
  @test ChainFT._exact_original_admission!(f,d,1,k,source)===:accepted
  quality_loop(f,k,2);GC.gc();t=@timed quality_loop(f,k,1000)
  @test !isnothing(t.value)&&t.value.reliable&&t.compile_time==0
  push!(rows,merge(resources(t),Dict("stage"=>"quality","type"=>string(T),"dense"=>dense,"case"=>"accepted","repetitions"=>1000,"result"=>repr(t.value),"scratch_sha"=>digest(f.joint.quality))))
 end
 for T in (Float32,Float64),n in (64,256)
  B=Matrix{T}(I,n,n);f=ChainFT.Factor(B);refactor_loop(f,B,2);GC.gc()
  t=@timed refactor_loop(f,B,20)
  @test RowValues.exact(f)&&t.compile_time==0
  push!(rows,merge(resources(t),Dict("stage"=>"refactor","type"=>string(T),"dimension"=>n,"repetitions"=>20,"joint_memory_after_refactor"=>BtranReuse.memory(f))))
 end
end
persist(joinpath(OUT,"slim-micro-"*(get(ENV,"MICRO_LABEL",ReuseSlim.ENABLED ? "final-candidate" : "final-reference"))*".toml"),Dict("passed"=>true,"slim"=>ReuseSlim.ENABLED,"rows"=>rows))
