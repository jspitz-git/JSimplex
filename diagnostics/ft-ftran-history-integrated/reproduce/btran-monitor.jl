module FTBtranMonitor

const WINDOW = 100
const THRESHOLD = 50
const SAMPLE_EVERY = 16
const ACTIVE = Ref(false)

const CycleSummary = @NamedTuple{
    cycle::Int, pivots::Int, corrected_pivots::Int, correction_solves::Int,
    peak_in_last_100::Int, first_alarm_pivot::Int, first_alarm_age::Int,
    samples::Int, sample_ns::UInt64, samples_before_alarm::Int, sample_ns_before_alarm::UInt64
}

mutable struct Monitor
    flags::Vector{UInt8}
    completed::Vector{CycleSummary}
    cycle::Int
    position::Int
    pivots::Int
    window_hits::Int
    peak::Int
    corrections::Int
    solves::Int
    pending::Bool
    first_alarm::Int
    alarm_age::Int
    samples::Int
    sampled_ns::UInt64
    alarm_samples::Int
    alarm_sampled_ns::UInt64
end

const MONITOR = Monitor(zeros(UInt8,WINDOW), CycleSummary[], -1, 1, 0, 0, 0, 0, 0,
                        false, 0, -1, 0, 0, 0, 0)

function start!()
    empty!(MONITOR.completed)
    MONITOR.cycle = -1
    ACTIVE[] = true
    nothing
end

function stop!()
    ACTIVE[] = false
    nothing
end

function snapshot(m)
    CycleSummary((m.cycle+1,m.pivots,m.corrections,m.solves,m.peak,m.first_alarm,
                  m.alarm_age,m.samples,m.sampled_ns,m.alarm_samples,m.alarm_sampled_ns))
end

function reset_cycle!(m, cycle)
    m.cycle >= 0 && push!(m.completed,snapshot(m))
    fill!(m.flags,0)
    m.cycle = cycle
    m.position = 1
    m.pivots = m.window_hits = m.peak = m.corrections = m.solves = 0
    m.pending = false
    m.first_alarm = 0
    m.alarm_age = -1
    m.samples = m.sampled_ns = m.alarm_samples = m.alarm_sampled_ns = 0
    nothing
end

@inline function cycle!(m,w)
    cycle = w.refactorizations + w.progress.refactorization_offset
    m.cycle != cycle && reset_cycle!(m,cycle)
end

@inline function commit!(w)
    ACTIVE[] || return nothing
    m = MONITOR
    cycle!(m,w)
    m.pivots += 1
    corrected = m.pending
    m.pending = false
    m.corrections += corrected
    @inbounds old = m.flags[m.position]
    @inbounds m.flags[m.position] = corrected
    m.window_hits += Int(corrected) - Int(old)
    m.position = m.position == WINDOW ? 1 : m.position+1
    if m.pivots >= WINDOW
        m.peak = max(m.peak,m.window_hits)
        if m.first_alarm == 0 && m.window_hits >= THRESHOLD
            m.first_alarm = w.iterations + w.progress.iteration_offset
            m.alarm_age = length(w.factorization.updates)-1
            m.alarm_samples = m.samples
            m.alarm_sampled_ns = m.sampled_ns
        end
    end
    nothing
end

@inline function timed(f,w,transposed)
    J = Main.JS
    kind = transposed ? :btran : :ftran
    if !ACTIVE[] || !transposed
        return J._timed_simplex(f,w,kind)
    end
    m = MONITOR
    cycle!(m,w)
    m.solves += 1
    m.pending = true
    m.solves % SAMPLE_EVERY == 0 || return J._timed_simplex(f,w,kind)
    start = time_ns()
    try
        return J._timed_simplex(f,w,kind)
    finally
        m.sampled_ns += time_ns()-start
        m.samples += 1
    end
end

function report()
    m = MONITOR
    cycles = copy(m.completed)
    m.cycle >= 0 && push!(cycles,snapshot(m))
    Dict("window"=>WINDOW,"threshold"=>THRESHOLD,"sample_every"=>SAMPLE_EVERY,
         "ring_bytes"=>sizeof(m.flags),
         "cycles"=>[Dict(string(k)=>v for (k,v) in pairs(row)) for row in cycles])
end

end
