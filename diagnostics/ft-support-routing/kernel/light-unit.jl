const ARM="prototype"
const LIGHT_UNIT=get(ENV,"FT_LIGHT","0")=="1"
include("load.jl");install!();include("pair.jl")
LIGHT_UNIT ? include("light.jl") : install_pair!()
include("fused-build.jl");FusedBuild.install!()
include("spike.jl");install_spike!()
include("btran-exact.jl");BtranReuse.install!()
include("reuse-slim.jl");ReuseSlim.install!()
using Test
function existing_handoff(ws,column,stop)
 paired_state=PairFT.state(ws,stop)
 JS._timed_simplex(ws,:ftran) do
  PairFT.entering!(ws,column,paired_state)
 end
end
function routed(ws,column,stop)
 LIGHT_UNIT||return existing_handoff(ws,column,stop)
 s=PairFT.state(ws,stop);PairFT.timed_entering!(ws,column,s)
end
function repeats(ws,column,stop,n)
 for _ in 1:n;routed(ws,column,stop);end
end
function new_ws()
 o=JS.SolverOptions(algorithm=:dual,pricing=:steepest_edge,basis_update=:forrest_tomlin,basis_refactorization=:native,refactorization_interval=240,simplex_strategy=:legacy,presolve=true,time_limit=Inf,verbose=false)
 JS.initialize_workspace(JS.read_mps(joinpath(SUITE,"inputs/afiro.mps")),o)
end
function main()
 ws=new_ws();stop=JS._guard_stop_callback(JS._SolveDeadline(time_ns(),Inf));n=length(ws.scratch.rho)
 fill!(ws.scratch.rho,1.0);column=ones(n);repeats(ws,column,stop,100)
 t=@timed repeats(ws,column,stop,2000)
 @testset "no escaping union-captured FTRAN handoff, no redundant tau copy" begin
  @test t.bytes==0
  @test Base.gc_alloc_count(t.gcstats)==0
  s=PairFT.state(ws,stop);PairFT.entering!(ws,column,s)
  fill!(ws.scratch.tau,123.0);old=copy(ws.scratch.tau)
  norm=dot(ws.scratch.rho,ws.scratch.rho);pivot=ws.scratch.row_solution[1]
  @test PairFT.weights!(ws,ws.scratch.rho,ws.scratch.tableau_row,ws.scratch.row_solution,1,pivot,norm,stop,s,false)
  @test isequal(ws.scratch.tau,old)
  ref=new_ws();fill!(ref.scratch.rho,1.0)
  JS._pipeline_basis_solve!(ref.scratch.row_solution,ref,column;prepare_update=true)
  @test JS.update_dual_pricing_weights!(ref,ref.scratch.rho,ref.scratch.tableau_row,ref.scratch.row_solution,1,ref.scratch.row_solution[1],norm,stop)
  @test isequal(ws.pricing_weights,ref.pricing_weights)
  @test isequal(s.tau,fill(-1.0,n))
  @test !Base.mightalias(s.tau,ws.scratch.tau)&&!Base.mightalias(s.tau,ws.pricing_weights)
 end
 persist(joinpath(OUT,"light-unit.toml"),Dict("passed"=>true,"calls"=>2000,"dimension"=>n,"bytes"=>t.bytes,"allocations"=>Base.gc_alloc_count(t.gcstats),"seconds"=>t.time,"light"=>LIGHT_UNIT))
end
Base.invokelatest(main)
function fallback_tests()
 @testset "original fallback for refined row, changed factor, missing state and callback" begin
  for mode in (:refined,:refactor,:missing)
   ws=new_ws();n=length(ws.scratch.rho);fill!(ws.scratch.rho,1.0);a=ones(n)
   stop=JS._guard_stop_callback(JS._SolveDeadline(time_ns(),Inf));s=PairFT.state(ws,stop);PairFT.entering!(ws,a,s)
   mode===:refactor&&JS.refactorize!(ws.factorization,JS.basis_matrix(ws))
   fill!(ws.scratch.tau,123.0)
   @test PairFT.weights!(ws,ws.scratch.rho,ws.scratch.tableau_row,ws.scratch.row_solution,1,ws.scratch.row_solution[1],dot(ws.scratch.rho,ws.scratch.rho),stop,mode===:missing ? nothing : s,mode===:refined)
   @test ws.scratch.tau!=fill(123.0,n)
   @test PairFT.state(ws,()->false)===nothing
  end
  ws=new_ws();ws.dual_devex_fallback=true;stop=JS._guard_stop_callback(JS._SolveDeadline(time_ns(),Inf))
  @test PairFT.state(ws,stop)===nothing
  n=length(ws.scratch.rho);out=PairFT.timed_entering!(ws,ones(n),nothing)
  @test isequal(out,fill(-1.0,n))
 end
end
LIGHT_UNIT&&Base.invokelatest(fallback_tests)
