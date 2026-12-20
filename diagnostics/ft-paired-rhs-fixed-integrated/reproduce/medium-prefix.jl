include("loader.jl")
Base.include(FixedIntegration.entry, Main, joinpath(SwapBoundaryIntegration.PREVIOUS, "medium-prefix.jl"))
