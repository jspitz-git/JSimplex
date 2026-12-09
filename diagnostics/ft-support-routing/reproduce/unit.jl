include("load-current.jl");include("route.jl");using Test
function synthetic(n=128)
 U=spdiagm(0=>Float64[isodd(i) ? -2 : 2 for i in 1:n])
 for j in 1:n;j%8==1 || (U[j-1,j]=.25);end
 d=(lower=spdiagm(0=>ones(n)),base_row_order=collect(1:n),scaling=ones(n),divide_scaling=false,
 upper_ids=[copy(U.rowval[nzrange(U,j)]) for j in 1:n],upper_values=[copy(U.nzval[nzrange(U,j)]) for j in 1:n],upper_order=collect(1:n),upper_positions=collect(1:n),column_order=collect(1:n),positions=collect(1:n),updates=NamedTuple[],compiled_order=collect(1:n),compiled_operations=Tuple{Int,Int,Float64}[],a=zeros(n))
 restore(d)
end
function main()
 @testset "Sparse route skips unreachable upper coefficients" begin
  f=synthetic();g=JS.copy_basis_factorization(f);unit=zeros(128);unit[1]=1.;x=zeros(128);y=similar(x)
  SparseRoute.reset!();SparseRoute.ENABLED[]=false;JS.transpose_solve!(x,f,JS._unit_transpose_rhs(f,unit,1));SparseRoute.ENABLED[]=true;SparseRoute.transpose!(y,g,JS._unit_transpose_rhs(g,unit,1))
  @test isequal(x,y) && isequal(f.work,g.work)
  @test get(SparseRoute.COUNTS,"upper_sparse",0)==1
 end
end
Base.invokelatest(main)
