const ARM="prototype"
const K=realpath(joinpath(@__DIR__,"../kernel"))
include(joinpath(K,"load.jl"));install!()
include(joinpath(K,"pair.jl"));include(joinpath(K,"light.jl"))
include(joinpath(K,"spike.jl"));install_spike!()
include(joinpath(K,"fused-build.jl"));FusedBuild.install!()
include(joinpath(K,"btran-exact.jl"));Base.invokelatest(()->BtranReuse.install!())
include(joinpath(K,"reuse-slim.jl"));Base.invokelatest(()->ReuseSlim.install!())
function restore(d)
 n=length(d.a);base=JS.TrialLowerBackend(copy(d.lower),copy(d.base_row_order),copy(d.scaling),d.divide_scaling,nothing,false,nothing,zeros(n))
 order=JS.UpperRowOrder(copy(d.upper_order),copy(d.upper_positions))
 upper=[JS.PackedUpperColumn{Float64}(JS.UpperRowIndices(copy(d.upper_ids[j]),order),copy(d.upper_values[j])) for j in 1:n]
 updates=[JS.ForrestTomlinUpdate{Float64}(u.pivot,copy(u.indices),copy(u.multipliers),copy(u.swapped_rows)) for u in d.updates]
 f=ChainFT.from_parts(base,upper,copy(d.column_order),copy(d.positions),updates,zeros(n),zeros(n),Vector{Int}[],JS.ForrestTomlinUpdate{Float64}[],0,nothing,JS.TriangularRowCache(Float64,n);enabled=true)
 @assert expected_factor(f) && RowValues.exact(f)
 c=JS._sync_triangular_rows!(f)
 @assert c.order==d.compiled_order && isequal(c.operations,d.compiled_operations)
 f
end
