const ARM="prototype"
include("load.jl");include("pair.jl");include("light.jl");include("spike.jl");install_spike!()
include("fused-build.jl");FusedBuild.install!()
include("btran-exact.jl");BtranReuse.install!()
include("reuse-slim.jl");ReuseSlim.install!()
using Test
@assert SpikeDirect.AUDIT
SpikeDirect.reset!()
@testset "borrow oracle restores scratch and counts only real prepared events" begin
 for T in (Float32,Float64)
  n=7;B=Matrix{T}(I,n,n);f=ChainFT.Factor(B);g=ChainFT.Factor(B)
  for i in 1:14
   row=mod(i-1,n)+1;rhs=zeros(T,n);rhs[row]=T(2);rhs[mod(row,n)+1]=T(.25)
   i==1&&(rhs.=T.(1:n))
   d=zeros(T,n);e=zeros(T,n);JS.forward_solve!(d,f,rhs);JS.forward_solve!(e,g,rhs)
   JS.replace_column!(f,d,row;zero_tolerance=T(1e-7));ChainFT.saved_replace_column!(g,e,row;zero_tolerance=T(1e-7))
   @test digest([(collect(c.indices),c.values) for c in f.upper])==digest([(collect(c.indices),c.values) for c in g.upper])
   @test RowValues.exact(f)&&RowValues.exact(g)
   B[:,row]=rhs
   i%7==0&&(JS.refactorize!(f,B);JS.refactorize!(g,B))
  end
 end
 c=SpikeDirect.COUNTS
 @test c["borrow_hits"]==c["oracle_borrow_equal"]==28
 @test c["original_copy_hits"]==28
 @test c["borrowed_elements"]==c["original_copied_elements"]==196
 @test !SpikeDirect.ORACLE[]
end
persist(joinpath(OUT,"spike-audit-unit.toml"),Dict("passed"=>true,"spike"=>SpikeDirect.report(),"source_checks"=>SPIKE_SOURCE_CHECKS))
