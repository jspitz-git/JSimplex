if !isdefined(Main,:SparseRoute)
 include("load-current.jl");include("route.jl");include("test-helpers.jl")
end
function main()
 @testset "Support from exact prepared L input" begin
  for row in (1,9,65)
   _,_,g,_,counts=compare_unit(synthetic(;lower=true),row)
   @test get(counts,"support_mapping_entries",0)==0
   @test get(counts,"lower_seed_entries",0)==128
  end
  for kind in (:sparse,:dense,:subnormal,:nonfinite)
   f=synthetic(;lower=true,permuted=true);c=SparseRoute.context(f);n=128
   src=fill(-0.,n);src[1]=1.;src[7]=-2.;src[64]=3.
   kind===:dense&&fill!(src,1.)
   kind===:subnormal&&(src[1]=nextfloat(0.);src[7]=-nextfloat(0.))
   kind===:nonfinite&&(src[7]=Inf)
   SparseRoute.clear!(c.lower_marks,c.lq)
   for i in 1:n;!iszero(src[i])&&SparseRoute.mark!(c.lower_marks,c.lq,i);end
   x=zeros(n);y=zeros(n);JS._sr_saved_lower_transpose!(x,f.base,src);work=copy(f.base.work)
   SparseRoute.lower!(y,f.base,src,c)
   @test isequal(x,y)&&isequal(work,f.base.work)
  end
 end
 persist(joinpath(OUT,"seed-unit.toml"),Dict("passed"=>true))
end
Base.invokelatest(main)
