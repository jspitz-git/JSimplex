include("spike-retention.jl")

const FT_BTRAN_MONITOR_MODE = get(ENV, "FT_BTRAN_MONITOR_MODE", "passive")
if FT_BTRAN_MONITOR_MODE == "passive"
    Base.include(SpikeRetention.monitor_entry, Main,
                 joinpath(SpikeRetention.PREVIOUS, "reproduce/monitor-worker.jl"))
elseif FT_BTRAN_MONITOR_MODE == "refactor"
    Base.include(SpikeRetention.alarm_entry, Main,
                 joinpath(@__DIR__, "../../ft-btran-monitor-refactor/worker.jl"))
else
    throw(ArgumentError("FT_BTRAN_MONITOR_MODE must be passive or refactor"))
end
