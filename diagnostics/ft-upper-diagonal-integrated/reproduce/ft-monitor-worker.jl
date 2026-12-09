include("upper-diagonal.jl")
Base.include(UpperDiagonalShortcut.predecessor_entry, Main,
             joinpath(@__DIR__, "../../ft-sparse-elimination-integrated/reproduce/ft-monitor-worker.jl"))
