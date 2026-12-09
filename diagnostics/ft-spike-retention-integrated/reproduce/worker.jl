include("spike-retention.jl")
Base.include(SpikeRetention.worker_entry, Main,
             joinpath(SpikeRetention.PREVIOUS, "reproduce/worker.jl"))
