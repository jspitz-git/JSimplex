include("sparse-elimination.jl")
Base.include(SparseElimination.wrap_worker_include, Main,
             joinpath(@__DIR__, "../../ft-spike-retention-integrated/reproduce/worker.jl"))
