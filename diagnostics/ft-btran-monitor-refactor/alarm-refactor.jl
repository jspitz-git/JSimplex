module BtranAlarmRefactor

using Main.FTBtranMonitor

const Intervention = @NamedTuple{
    pivot::Int, cycle::Int, alarm_age::Int, completed_updates::Int, total_refactorizations::Int
}
const INTERVENTIONS = Intervention[]

@inline function choose(w, ordinary_reason)
    ordinary_reason === :none && FTBtranMonitor.ACTIVE[] || return ordinary_reason
    m = FTBtranMonitor.MONITOR
    if m.first_alarm != 0 &&
       m.first_alarm == w.iterations + w.progress.iteration_offset &&
       m.cycle == w.refactorizations + w.progress.refactorization_offset
        return :btran_alarm
    end
    return :none
end

function record!(w, completed_updates)
    m = FTBtranMonitor.MONITOR
    count = w.refactorizations + w.progress.refactorization_offset
    @assert count == m.cycle+1
    push!(INTERVENTIONS,Intervention((m.first_alarm,m.cycle+1,m.alarm_age,completed_updates,count)))
    nothing
end

report() = [Dict(string(k)=>v for (k,v) in pairs(row)) for row in INTERVENTIONS]

end
