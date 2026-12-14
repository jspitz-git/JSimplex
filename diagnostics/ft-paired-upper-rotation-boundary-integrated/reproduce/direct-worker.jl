include("fusion-loader.jl")
Base.include(PairedFusionIntegration.entry, Main, joinpath(PairedFusionIntegration.PREVIOUS, "direct-worker.jl"))
