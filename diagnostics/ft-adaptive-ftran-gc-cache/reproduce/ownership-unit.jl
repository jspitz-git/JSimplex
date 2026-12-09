include("load.jl")
include("select-proof.jl")
using Test
const AF=AdaptiveFtran
function replace_lower!(f,L)
 b=f.base
 f.base=JS.TrialLowerBackend(L,b.row_order,b.scaling,b.divide_scaling,b.diagonal,b.normalize_requested,b.fallback,b.work)
 f
end
function made_refactored()
 B=Matrix{Float64}(I,16,16);B[2,1]=.25;f=ChainFT.Factor(B);AF.lower_ok(f)
 refs=(WeakRef(f.base.lower.colptr),WeakRef(f.base.lower.rowval),WeakRef(f.base.lower.nzval))
 JS.refactorize!(f,2B);AF.lower_ok(f)
 f,refs
end
function main()
 f=ChainFT.Factor(Matrix{Float64}(I,16,16));AF.reset!();@test AF.lower_ok(f)
 for which in 1:3
  L=f.base.lower
  arrays=(which==1 ? copy(L.colptr) : L.colptr,which==2 ? copy(L.rowval) : L.rowval,which==3 ? copy(L.nzval) : L.nzval)
  old=get(AF.COUNTS,"lower_proof_builds",0)
  replace_lower!(f,SparseMatrixCSC(size(L,1),size(L,2),arrays...))
  @test AF.lower_ok(f)
  @test get(AF.COUNTS,"lower_proof_builds",0)==old+1
  GC.gc(true);@test AF.lower_ok(f)
  @test get(AF.COUNTS,"lower_proof_builds",0)==old+1
 end
 # Same backing arrays with a different wrapper shape must invalidate.
 L=f.base.lower;old=get(AF.COUNTS,"lower_proof_builds",0)
 replace_lower!(f,SparseMatrixCSC(17,16,L.colptr,L.rowval,L.nzval))
 @test !AF.lower_ok(f)
 @test get(AF.COUNTS,"lower_proof_builds",0)==old+1
 GC.gc(true);@test !AF.lower_ok(f)
 @test get(AF.COUNTS,"lower_proof_builds",0)==old+1
 replace_lower!(f,L);@test AF.lower_ok(f)
 # Explicit contract for modifying previously read-only content.
 value=L.nzval[1];L.nzval[1]=NaN;AF.invalidate!(f)
 @test !AF.lower_ok(f)
 old=get(AF.COUNTS,"lower_proof_builds",0);GC.gc(true);@test !AF.lower_ok(f)
 @test get(AF.COUNTS,"lower_proof_builds",0)==old
 L.nzval[1]=value;AF.invalidate!(f);@test AF.lower_ok(f)
 p=AF.PROOFS[f]
 @test p.colptr.value===L.colptr&&p.rowval.value===L.rowval&&p.nzval.value===L.nzval
 @test all(T->T in (WeakRef,NTuple{6,Int},Bool),fieldtypes(typeof(p)))
 # Length guards remain O(1) even on manually changed test backing capacity.
 old=get(AF.COUNTS,"lower_proof_builds",0);push!(L.rowval,16);push!(L.nzval,1.)
 @test AF.lower_ok(f)
 @test get(AF.COUNTS,"lower_proof_builds",0)==old+1
 pop!(L.rowval);pop!(L.nzval);@test AF.lower_ok(f)
 # No old numeric arrays may remain strongly held by the proof.
 g,refs=made_refactored();GC.gc(true)
 @test all(w->isnothing(w.value),refs)
 @test AF.lower_ok(g)
 # New copy key owns a distinct proof while sharing read-only L safely.
 c=JS.copy_basis_factorization(g);@test AF.lower_ok(c)
 @test AF.PROOFS[c]!==AF.PROOFS[g]
 @test c.base.lower.colptr===g.base.lower.colptr
end
passed=false
try
 @testset "backing proof invalidation and ownership" begin main() end
 global passed=true
finally
 persist(ARGS[1],Dict("passed"=>passed,"version"=>LOWER_PROOF_VERSION,"counts"=>copy(AF.COUNTS),"no_LP_solve"=>true))
end
