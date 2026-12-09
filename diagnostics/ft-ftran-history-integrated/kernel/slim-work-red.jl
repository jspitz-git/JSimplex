include("btran-unit.jl")
@testset "work regressions" begin
@testset "certificate reads only numerically active rows" begin
 for T in (Float32,Float64)
  n=64;U=Matrix{T}(I,n,n)*T(4);U[1,2]=one(T);U[2,n]=one(T)
  for i in 3:n-1;U[i,n]=one(T);end
  f=fromU(U);column=copy(U[:,1]);column[n]+=T(.25)
  d,k,source,cache=capture_prepare(f,1,column)
  @test ChainFT._exact_original_admission!(f,d,1,k,source)===:accepted
  empty!(BtranReuse.COUNTS);BtranReuse.ACTIVE[]=true
  @test BtranReuse.certificate!(f,d,1,k,source,true)===:accepted
  if BtranReuse.AUDIT
   @test get(BtranReuse.COUNTS,"certificate_coefficient_reads",0)<=4
  end
 end
end
@testset "sparse quality reuses exact owned coefficient rows" begin
 for T in (Float32,Float64)
  n=256;U=Matrix{T}(I,n,n)*T(4);U[1,2]=one(T);U[2,n]=one(T)
  for i in 3:n-1;U[i,n]=one(T);end
  f=fromU(U);column=copy(U[:,1]);column[n]+=T(.25)
  d,k,source,cache=capture_prepare(f,1,column)
  empty!(ChainFT.COUNTS)
  @test ChainFT._exact_original_admission!(f,d,1,k,source)===:accepted
  if ChainFT.AUDIT_WORK
   @test get(ChainFT.COUNTS,:quality_cache_entries,0)==5
   @test get(ChainFT.COUNTS,:quality_oracle_checks,0)==1
  end
 end
end

end
