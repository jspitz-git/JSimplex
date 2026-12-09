include("worker.jl")
Base.include(ex -> ex == :(include("worker.jl")) ? :(nothing) : ex, Main,
             joinpath(@__DIR__, "../../ft-upper-diagonal-integrated/reproduce/guard-check.jl"))
