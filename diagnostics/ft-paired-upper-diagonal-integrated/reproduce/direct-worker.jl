include("paired-upper-diagonal.jl")
Base.include(PairedUpperDiagonal.entry, Main, joinpath(PairedUpperDiagonal.PREVIOUS, "direct-worker.jl"))
