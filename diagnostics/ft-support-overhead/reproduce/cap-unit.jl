if !isdefined(Main,:SparseRoute)
 include("load-current.jl");include("route.jl");include("test-helpers.jl")
end
function main()
 @testset "Invalidated idle L index cannot retain dense old capacity" begin
  f=synthetic(;lower=true,dense_lower=true);c=SparseRoute.context(f)
  @test SparseRoute.ensure_lower!(c,f.base)
  @test length(c.cols.ref.mem)>256
  JS.refactorize!(f,Matrix{Float64}(I,128,128))
  @test c.lower===nothing&&!c.lower_ok&&isempty(c.cols)
  @test length(c.cols.ref.mem)<=2max(c.n,nnz(f.base.lower)-c.n)
  u=zeros(128);u[128]=1.;x=similar(u);JS.transpose_solve!(x,f,JS._unit_transpose_rhs(f,u,128))
  @test isequal(x,u)
  @test length(c.cols.ref.mem)<=256
 end
 persist(joinpath(OUT,"cap-unit.toml"),Dict("passed"=>true))
end
Base.invokelatest(main)
