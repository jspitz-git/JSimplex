include("load.jl")
include("select-proof.jl")
using Test
const AF=AdaptiveFtran
function gc_live()
 f=ChainFT.Factor(Matrix{Float64}(I,32,32))
 AF.reset!();@test AF.lower_ok(f)
 before=get(AF.COUNTS,"lower_proof_builds",0)
 for _ in 1:4
  GC.gc(true)
  @test AF.lower_ok(f)
 end
 after=get(AF.COUNTS,"lower_proof_builds",0)
 @test after==before
 @test length(f.work)==32 # f is still live across all collections
 (before,after)
end
passed=false;counts=(0,0)
try
 @testset "live L proof survives GC" begin global counts=gc_live() end
 global passed=true
finally
 persist(ARGS[1],Dict("passed"=>passed,"version"=>LOWER_PROOF_VERSION,"counts"=>copy(AF.COUNTS),"no_LP_solve"=>true))
end
