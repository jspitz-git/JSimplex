const ARM="prototype"
include("load.jl");include("fused-build.jl");FusedBuild.install!()
include("pair.jl");include("light.jl");include("spike.jl");install_spike!();include("btran-exact.jl");BtranReuse.install!()
include("reuse-slim.jl");ReuseSlim.install!()
using Test
captured_error(fn)=try;fn();nothing;catch e;(typeof(e),sprint(showerror,e));end
@testset "original physical index bounds precede canonical guard" begin
 for T in (Float32,Float64)
  U=SparseMatrixCSC(2,2,[1,2,4],[0,1,2],T[1,1,1])
  raw=ChainFT.native(Matrix{T}(I,2,2));raw.upper=[JS.PackedUpperColumn{T}(copy(U.rowval[nzrange(U,j)]),copy(U.nzval[nzrange(U,j)])) for j in 1:2]
  original=captured_error(()->ChainFT.take_native!(raw))
  candidate=captured_error(()->FusedBuild.pack(U,[1,2],[1,2]))
  @test original[1]===BoundsError
  @test candidate==original
 end
end

persist(joinpath(OUT,"bad-row-unit.toml"),Dict("passed"=>true))
