include("unit-full.jl")
function validate()
 @assert SparseRoute.WORK&&Threads.nthreads()==BLAS.get_num_threads()==1
 reports=Dict{String,Any}[]
 tests=@testset "Fourteen stored runtime states" begin
  for entry in TOML.parsefile(joinpath(OUT,"export.toml"))["states"]
   path=entry["canonical"];sha=bytes2hex(open(sha256,path));@test sha==entry["sha"]
   d=deserialize(path);f=restore(d)
   g=restore(d);@test numeric_digest(f)==numeric_digest(g)
   x,f,g,rc,c=compare_unit(f,d.unit_row;candidate=g)
   @test isequal(x,d.oracle_unit)
   @test expected_factor(f)&&expected_factor(g)&&RowValues.exact(f)&&RowValues.exact(g)
   @test f.joint.valid&&g.joint.valid&&f.joint.slot==d.unit_row
   # Original compensated U-transformation residual calculation and acceptance;
   # full B is not present in these saved records, so do not invent a B audit.
   rhs=zeros(length(x));rhs[f.positions[d.unit_row]]=1.
   sf=JS.SolveQualityScratch(Float64,length(x));sg=JS.SolveQualityScratch(Float64,length(x))
   qf=JS._compensated_solve_quality!(sf,ChainFT.UpperView(f),f.joint.row,rhs,ChainFT.POLICY64,true)
   qg=JS._compensated_solve_quality!(sg,ChainFT.UpperView(g),g.joint.row,rhs,ChainFT.POLICY64,true)
   @test ChainFT.same_quality(qf,qg)
   @test all(isequal(getfield(sf,k),getfield(sg,k)) for k in fieldnames(typeof(sf)))
   # Actual next numerical consumers use identical captured inputs, including
   # paired FTRAN; no extra quality calculations enter the candidate path.
   for fact in (f,g)
    y=similar(x);JS.forward_solve!(y,fact,d.a);@test isequal(y,d.oracle_a)
    JS._ordinary_forward_solve!(y,fact,d.b);@test isequal(y,d.oracle_b)
    state=PairFT.State(length(x));PairFT.kernel!(y,state,fact,d.a,d.b)
    @test isequal(y,d.oracle_a)&&isequal(state.tau,d.oracle_b)
   end
   @test bytes2hex(open(sha256,path))==sha
   ctx=get(SparseRoute.STATES,g,nothing)
   memory=isnothing(ctx) ? Dict("owned_capacity_bytes"=>0,"reachable_bytes"=>0,"has_lower_index"=>false) : Dict("owned_capacity_bytes"=>SparseRoute.payload(ctx),"reachable_bytes"=>Base.summarysize(ctx),"has_lower_index"=>!isempty(ctx.cols),"lower_nnz"=>isnothing(ctx.lower) ? 0 : nnz(ctx.lower),"queue_capacity_bytes"=>sizeof(ctx.uq.ref.mem)+sizeof(ctx.lq.ref.mem))
   push!(reports,Dict("state"=>entry["state"],"iteration"=>entry["iteration"],"age"=>entry["age"],"passed"=>true,"reference_counts"=>rc,"candidate_counts"=>c,"memory"=>memory,"u_quality_available"=>!isnothing(qf),"u_quality_reliable"=>!isnothing(qf)&&qf.reliable,"full_original_B_available"=>false))
   println("VALIDATED ",entry["state"]," upper_sparse=",get(c,"upper_sparse",0)," lower_sparse=",get(c,"lower_sparse",0));flush(stdout)
  end
 end
 persist(joinpath(OUT,"validation.toml"),Dict("passed"=>true,"assertions"=>Test.get_test_counts(tests).passes+Test.get_test_counts(tests).cumulative_passes,"states"=>reports,"source_checks"=>merge(copy(BODY_CHECKS),copy(ReuseSlim.CHECKS),copy(BtranReuse.CHECKS),copy(SparseRoute.SOURCE_CHECKS)),"no_lp_solve"=>true,"full_original_B_available"=>false))
end
Base.invokelatest(validate)
