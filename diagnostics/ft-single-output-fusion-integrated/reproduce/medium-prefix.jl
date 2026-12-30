include("loader.jl")
Base.include(SingleOutputIntegration.entry, Main, joinpath(SwapBoundaryIntegration.PREVIOUS, "medium-prefix.jl"))
