include("loader.jl")
Base.include(FixedPermutationIntegration.entry, Main, joinpath(SwapBoundaryIntegration.PREVIOUS, "direct-worker.jl"))
