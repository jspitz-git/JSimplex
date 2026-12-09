include("upper-gaps.jl")
Base.include(UpperGaps.predecessor_entry, Main,
             joinpath(@__DIR__, "../../ft-upper-diagonal-integrated/reproduce/ft-monitor-worker.jl"))
