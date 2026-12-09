const ARM="prototype"
const K=realpath(joinpath(@__DIR__,"../kernel"))
const KERNEL_DIR=K
include(joinpath(K,"load.jl"));install!()
include(joinpath(K,"pair.jl"));include(joinpath(K,"light.jl"))
include(joinpath(K,"spike.jl"));install_spike!()
include(joinpath(K,"fused-build.jl"));FusedBuild.install!()
include(joinpath(K,"btran-exact.jl"));Base.invokelatest(()->BtranReuse.install!())
include(joinpath(K,"reuse-slim.jl"));Base.invokelatest(()->ReuseSlim.install!())
include("route.jl");SparseRoute.ENABLED[]=true
