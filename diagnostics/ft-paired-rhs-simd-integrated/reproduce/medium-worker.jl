include("loader.jl")
Base.include(SimdIntegration.entry, Main, joinpath(SwapBoundaryIntegration.PREVIOUS, "medium-worker.jl"))
