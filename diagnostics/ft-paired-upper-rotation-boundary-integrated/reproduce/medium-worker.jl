include("fusion-loader.jl")
Base.include(PairedFusionIntegration.entry, Main, joinpath(PairedFusionIntegration.PREVIOUS, "medium-worker.jl"))
