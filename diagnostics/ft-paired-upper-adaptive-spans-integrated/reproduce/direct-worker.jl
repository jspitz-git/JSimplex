include("loader.jl")
Base.include(AdaptiveSpanIntegration.entry, Main, joinpath(SwapBoundaryIntegration.PREVIOUS, "direct-worker.jl"))
