include("suffix-loader.jl")
Base.include(DiagonalSuffixIntegration.entry, Main, joinpath(DiagonalSuffixIntegration.PREVIOUS, "ft-monitor-worker.jl"))
