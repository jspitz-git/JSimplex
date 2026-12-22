include("loader.jl")
Base.include(PermutationIntegration.entry, Main, joinpath(SwapBoundaryIntegration.PREVIOUS, "medium-worker.jl"))
