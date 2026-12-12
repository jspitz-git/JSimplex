include("suffix-loader.jl")
Base.include(DiagonalSuffixIntegration.entry, Main, joinpath(DiagonalSuffixIntegration.PREVIOUS, "direct-worker.jl"))
