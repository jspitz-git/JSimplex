include("worker.jl")
Base.include(ex -> ex == :(include("worker.jl")) ? :(nothing) : ex, Main,
             joinpath(@__DIR__, "../../ft-sparse-elimination-integrated/reproduce/guard-check.jl"))
Base.include(ex -> ex == :(include("upper.jl")) ? :(nothing) : ex, Main,
             joinpath(@__DIR__, "../../ft-upper-diagonal-shortcut/unit.jl"))
