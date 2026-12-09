include("support-refresh.jl")
Base.include(SupportRefresh.entry, Main,
             joinpath(@__DIR__, "../../ft-upper-signs-full/reproduce/worker.jl"))
