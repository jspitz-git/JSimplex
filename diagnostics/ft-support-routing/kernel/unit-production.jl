const ARM=only(ARGS)
@assert ARM in ("ft","hh","prototype")
include("install.jl");using Test
options(limit)=JS.SolverOptions(algorithm=:dual,pricing=:steepest_edge,basis_update=MODE_KIND,basis_refactorization=:native,
 refactorization_interval=240,simplex_strategy=:legacy,presolve=true,time_limit=Inf,iteration_limit=limit,verbose=false,log_level=Logging.Debug)
function lifecycle!()
 fill!(FactoryCounts,0)
 B=[3.0 .25 0; .5 2 .125; 0 .25 4];f=JS._basis_factorization(B,options(typemax(Int)))
 JS.refactorize!(f,B);g=JS.copy_basis_factorization(f)
 @testset "Original production lifecycle observed without numeric changes" begin
  @test expected_factor(f)&&expected_factor(g)
  @test FactoryCounts==[1,1,1]
  @test g!==f && g.work!==f.work
  rhs=ones(3);x=zeros(3);y=zeros(3)
  JS.forward_solve!(x,f,rhs);JS.transpose_solve!(y,f,rhs)
  @test JS.solve_quality!(JS.SolveQualityScratch(Float64,3),B,x,rhs,JS.NumericalPolicy(Float64;simplex_strategy=:legacy)).reliable
  @test JS.solve_quality!(JS.SolveQualityScratch(Float64,3),B,y,rhs,JS.NumericalPolicy(Float64;simplex_strategy=:legacy);transposed=true).reliable
  JS.refactorize!(f,B+I);JS.forward_solve!(x,g,rhs)
  @test JS.solve_quality!(JS.SolveQualityScratch(Float64,3),B,x,rhs,JS.NumericalPolicy(Float64;simplex_strategy=:legacy)).reliable
  @test expected_factor(f)&&FactoryCounts==[1,2,1]
 end
 nothing
end
function endpoint(model,r)
 d=Dict("status"=>string(r.status),"message"=>r.message,"iterations"=>r.statistics.iterations,"refactorizations"=>r.statistics.refactorizations)
 if r.status==JS.OPTIMAL
  d["objective_bits"]=string(reinterpret(UInt64,r.objective_value),base=16)
  d["primal_sha256"]=bytes2hex(sha256(reinterpret(UInt8,r.primal)))
  d["original_feasible"]=JS._original_primal_feasible(model,r.primal,options(1).primal_tolerance)
  cert=get(Certificate.SHAPES,size(model.A),[0,0,0]);d["certificate_true_calls"]=cert[2];d["certificate_last"]=cert[3]==1
 end
 d
end
function main()
 @assert Threads.nthreads()==BLAS.get_num_threads()==1
 cases=[(name,limit) for name in ("afiro","sc50a") for limit in (3,typemax(Int))]
 baseline=Dict[]
 if ARM!="prototype"
  @assert !isdefined(JS,:TrialLowerBackend) && !isdefined(Main,:ChainFT)
  for (name,limit) in cases
   model=JS.read_mps(joinpath(SUITE,"inputs",name*".mps"))
   empty!(Certificate.SHAPES)
   r=with_logger(NullLogger()) do;JS.solve(model;options=options(limit),relax_integrality=true);end
   d=endpoint(model,r);persist(joinpath(OUT,"unit-"*ARM*"-baseline-"*name*"-"*(limit==3 ? "limited" : "full")*".toml"),d)
   @assert limit==typemax(Int) ? r.status==JS.OPTIMAL : r.status in (JS.OPTIMAL,JS.ITERATION_LIMIT)
   @assert r.status!=JS.OPTIMAL || (d["original_feasible"] && d["certificate_true_calls"]>0 && d["certificate_last"])
   push!(baseline,d)
  end
 end
 install!()
 Base.invokelatest(lifecycle!) # newly observed methods must run in latest world
 if ARM!="prototype"
  @testset "Production endpoint exact before/after observation" begin
   for ((name,limit),expected) in zip(cases,baseline)
    model=JS.read_mps(joinpath(SUITE,"inputs",name*".mps"))
    empty!(Certificate.SHAPES)
    r=with_logger(NullLogger()) do;Base.invokelatest(JS.solve,model;options=options(limit),relax_integrality=true);end
    d=endpoint(model,r);persist(joinpath(OUT,"unit-"*ARM*"-observed-"*name*"-"*(limit==3 ? "limited" : "full")*".toml"),d)
    @assert limit==typemax(Int) ? r.status==JS.OPTIMAL : r.status in (JS.OPTIMAL,JS.ITERATION_LIMIT)
    @assert r.status!=JS.OPTIMAL || (d["original_feasible"] && d["certificate_true_calls"]>0 && d["certificate_last"])
    @test d==expected
    @test !isdefined(JS,:TrialLowerBackend) && !isdefined(Main,:ChainFT)
   end
  end
 end
 @testset "Original cloned AST bodies exact" begin
  @test all(values(BODY_CHECKS))
 end
 persist(joinpath(OUT,"unit-"*ARM*".toml"),Dict("passed"=>true,"factory_counts"=>copy(FactoryCounts),"ast_body_checks"=>BODY_CHECKS,"production_solve_pairs"=>length(baseline),"prototype_sources_absent"=>!isdefined(JS,:TrialLowerBackend)))
end
Base.invokelatest(main)
