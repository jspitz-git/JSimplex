include("load.jl")
include("stages.jl")
using Test
const A=AdaptiveStages
function main()
 n=64;L=spdiagm(0=>ones(n),-1=>fill(.25,n-1));rhs=zeros(n);rhs[end]=2
 expected=copy(rhs);A.lower_single!(expected,L,false)
 empty!(A.COUNTS);x=copy(rhs);A.lower_single!(x,L,true)
 @test isequal(x,expected)
 @test get(A.COUNTS,"lower_terms",0)==0
 y=ones(n);yr=copy(y);xr=copy(rhs);A.lower_pair!(xr,yr,L,false,false)
 empty!(A.COUNTS);x=copy(rhs);A.lower_pair!(x,y,L,true,false)
 @test isequal(x,xr)&&isequal(y,yr)
 @test get(A.COUNTS,"lower_terms",0)==n-1
 order=JS.UpperRowOrder(n)
 upper=[JS.PackedUpperColumn{Float64}(JS.UpperRowIndices(j==1 ? [j] : [j-1,j],order),j==1 ? [-2.] : [.25,-2.]) for j in 1:n]
 rhs=zeros(n);rhs[1]=2;expected=copy(rhs);A.upper_single!(expected,upper,1:n,order,false)
 empty!(A.COUNTS);x=copy(rhs);A.upper_single!(x,upper,1:n,order,true)
 @test isequal(x,expected)
 @test get(A.COUNTS,"upper_terms",0)==0
 @test all(signbit(x[i]) for i in 2:n)
 y=ones(n);yr=copy(y);xr=copy(rhs);A.upper_pair!(xr,yr,upper,1:n,order,false,false)
 empty!(A.COUNTS);x=copy(rhs);A.upper_pair!(x,y,upper,1:n,order,true,false)
 @test isequal(x,xr)&&isequal(y,yr)
 @test get(A.COUNTS,"upper_terms",0)==n-1
end
passed=false
try
 @testset "exact independent sparse FTRAN stages" begin main() end
 global passed=true
finally
 persist(ARGS[1],Dict("passed"=>passed,"scope"=>"synthetic stage RED/GREEN; no LP solve","counts"=>copy(A.COUNTS)))
end
