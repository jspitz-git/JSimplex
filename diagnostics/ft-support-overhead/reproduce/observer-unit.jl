include("load-current.jl");const ROUTE_PATH=joinpath(@__DIR__,"route.jl");include(ROUTE_PATH);include("oracle.jl");include("test-helpers.jl")
function main()
 f=synthetic(;lower=true);c=SparseRoute.context(f);SparseRoute.ensure_lower!(c,f.base)
 error_message="";d=try FullOracle.memory(f,"existing_context") catch err;error_message=sprint(showerror,err);nothing end
 persist(joinpath(OUT,"observer-unit.toml"),Dict("passed"=>d isa Dict,"message"=>error_message,"no_lp_solve"=>true))
 @test d isa Dict&&d["holds_current_lower"]&&d["column_capacity_within_current_bound"]
end
Base.invokelatest(main)
