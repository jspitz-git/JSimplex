include("singleton-cache.jl")
Base.include(PairedSingletonIntegration.entry, Main, joinpath(PairedSingletonIntegration.PREVIOUS, "direct-worker.jl"))
