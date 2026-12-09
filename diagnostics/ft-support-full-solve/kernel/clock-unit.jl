const ARM="prototype"
include("load.jl");install!();include("pair.jl");include("light.jl")
include("costs.jl");install_costs!()
using Test
@testset "exclusive meter and wrapped original numerical helpers" begin
 Costs.reset!(10)
 a=Costs.enter(1,2);b=Costs.enter(7,2);Costs.leave(7,b);Costs.leave(1,a)
 r=Costs.report()["scopes"]
 @test r["enter_dse"]["ordinary_ftran_inside_calls"]==1
 @test r["ordinary_ftran"]["calls"]==1
 @test r["enter_dse"]["inclusive_seconds"]>=r["enter_dse"]["exclusive_seconds"]
 @test all(values(COST_BODY_CHECKS))
 Costs.ACTIVE[]=false
 for n in (1,7)
  A=Matrix{Float64}(I,n,n);f=ChainFT.Factor(A);g=ChainFT.Factor(A)
  s=PairFT.State(n);a=collect(1.0:n);b=reverse(a);x=zeros(n);xr=zeros(n);yr=zeros(n)
  PairFT.kernel!(x,s,f,a,b);JS.forward_solve!(xr,g,a);JS._ordinary_forward_solve!(yr,g,b)
  @test isequal(x,xr)&&isequal(s.tau,yr)
 end
end
@testset "nested same-label and exceptional numerical scopes" begin
 Costs.reset!(10)
 a=Costs.enter(7,2);b=Costs.enter(7,2)
 try
  try;error("bounded marker")
  finally;Costs.leave(7,b);end
 catch e
  @test e isa ErrorException
 finally;Costs.leave(7,a);end
 r=Costs.report()["scopes"]["ordinary_ftran"]
 @test r["calls"]==2&&r["outer_calls"]==1
 f=ChainFT.Factor(Matrix{Float64}(I,7,7));s=PairFT.State(7)
 @test_throws DimensionMismatch PairFT.kernel!(zeros(8),s,f,ones(7),ones(7))
 @test Costs.DEPTH[]==0&&all(iszero,Costs.LABEL_DEPTH)
 x=zeros(7);PairFT.kernel!(x,s,f,ones(7),fill(2.0,7))
 @test x==ones(7)&&s.tau==fill(2.0,7)
 @test Costs.report()["scopes"]["pair_kernel"]["outer_calls"]==2
 Costs.ACTIVE[]=false
end
persist(joinpath(OUT,get(ENV,"FT_PAIR_SEQUENTIAL","0")=="1" ? "clock-unit-sequential.toml" : "clock-unit.toml"),Dict("passed"=>true,"checks"=>copy(COST_BODY_CHECKS)))
