include("loader.jl")
Base.include(SingleDiagonalIntegration.entry, Main, joinpath(SwapBoundaryIntegration.PREVIOUS, "medium-worker.jl"))
