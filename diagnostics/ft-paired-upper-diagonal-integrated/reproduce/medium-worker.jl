include("paired-upper-diagonal.jl")
Base.include(PairedUpperDiagonal.entry, Main, joinpath(PairedUpperDiagonal.PREVIOUS, "medium-worker.jl"))
