include("../../ft-upper-signs-search/signs.jl")
include("cache.jl")
directory = joinpath(@__DIR__, "../../ft-upper-gaps-integrated/reproduce")
filename = ARGS[3] == "medium" ? "medium-check.jl" : "worker.jl"
Base.include(DiagonalSigns.entry, Main, joinpath(directory, filename))
