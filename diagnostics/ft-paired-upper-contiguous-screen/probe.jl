module ContiguousUpperProbe

include("spans.jl")
using .ContiguousSpans: Span, rebuild!, rotate!, matches

const F = Main.PairedUpperFusion
const P = Main.PackedPair
const K = Main.PairedSingletonCache
const ACTIVE = Ref(false)
const CALLS = Ref(0)
const WIDTH = 24000
const STRIDE = 257
const SAMPLES_PER_WINDOW = 12
const REPEATS = 8
const MIN_SPAN = 8
const WINDOWS = 8
const COUNTS = zeros(Int,9,WINDOWS)
const SAMPLES = Dict{String,Any}[]
const KEYS = ("calls","ready","reuses","rebuilds","rotations","maintenance_ns","publication_ns",
              "peak_spans","peak_capacity_bytes")

mutable struct Metadata
    spans::Vector{Span}
    order::WeakRef
    destination::WeakRef
    age::Int
end
const META = Metadata(Span[],WeakRef(nothing),WeakRef(nothing),-1)
const PUBLICATION = Ref((UInt(0),-1,0))

@inline window(call) = min(cld(max(1,call), WIDTH), WINDOWS)

function published!(f,first)
    ACTIVE[] || return nothing
    started = time_ns()
    PUBLICATION[] = (objectid(f),length(f.updates),first)
    COUNTS[7,window(CALLS[]+1)] += time_ns()-started
    return nothing
end

function maintain!(metadata,f,order)
    physical = order.order
    destination = f.column_order
    age = length(f.updates)
    owned = metadata.order.value === order && metadata.destination.value === destination
    owned && metadata.age == age && return 0
    if owned && metadata.age + 1 == age && age > 0
        pivot = last(f.updates).pivot
        if PUBLICATION[] == (objectid(f),age,pivot) &&
           rotate!(metadata.spans,pivot,physical[end],destination[end])
            metadata.age = age
            return 1
        end
    end
    rebuild!(metadata.spans,physical,destination)
    metadata.order = WeakRef(order)
    metadata.destination = WeakRef(destination)
    metadata.age = age
    return 2
end

function tail!(mode,data,f,columns,order,sx,sy,cache,prefix)
    for slot in lastindex(columns):-1:(prefix+1)
        j = columns[slot]
        id = order.order[j]
        d = @inbounds cache[id]
        F.step!(mode,data,f.upper,j,id,d,order,sx,sy)
    end
    return nothing
end

function scalar_output!(data,destinations,order,cache,result,first,last)
    for j in first:last
        destination = destinations[j]
        physical = order.order[j]
        value = data[physical]
        d = @inbounds cache[physical]
        F.store!(result,destination,physical,P.firstlane(value)/d,P.secondlane(value)/d)
    end
    return nothing
end

function span_output!(data,destinations,order,cache,result,prefix,spans)
    first = 1
    for span in spans
        first > prefix && break
        count = min(span.count,prefix-first+1)
        if count >= MIN_SPAN
            for offset in 0:count-1
                physical = span.physical + offset
                destination = span.destination + offset
                value = data[physical]
                d = @inbounds cache[physical]
                F.store!(result,destination,physical,P.firstlane(value)/d,P.secondlane(value)/d)
            end
        else
            scalar_output!(data,destinations,order,cache,result,first,first+count-1)
        end
        first += count
    end
    return nothing
end

function timed!(mode,trial,f,columns,order,sx,sy,cache,prefix,result,spans,fast)
    start = time_ns()
    tail!(mode,trial,f,columns,order,sx,sy,cache,prefix)
    divided_at = time_ns()
    if fast
        span_output!(trial,f.column_order,order,cache,result,prefix,spans)
    else
        scalar_output!(trial,f.column_order,order,cache,result,1,prefix)
    end
    emitted_at = time_ns()
    F.emit!(trial,f.column_order,order,result,prefix+1,length(trial))
    stop = time_ns()
    return (Int(emitted_at-divided_at),Int(divided_at-start),Int(stop-emitted_at))
end

same_bits(a,b) = reinterpret(UInt64,a) == reinterpret(UInt64,b)

function same_output(a,b)
    return same_bits(a.out,b.out) && same_bits(a.tau,b.tau) &&
        same_bits(a.work,b.work) && same_bits(a.second_work,b.second_work)
end

function measure!(trial,input,args,expected,arms)
    phases = zeros(Int,3,2)
    for _ in 1:REPEATS, fast in arms
        copyto!(trial,input)
        times = timed!(args[1],trial,args[2:end]...,fast)
        for phase in eachindex(times)
            phases[phase,Int(fast)+1] += times[phase]
        end
    end
    @assert same_output(expected,args[end-1])
    return [phases[:,1],phases[:,2]]
end

function covered_slots(spans,prefix)
    covered = 0
    for span in spans
        available = min(span.count,prefix)
        available >= MIN_SPAN && (covered += available)
        prefix -= available
        prefix == 0 && break
    end
    return covered
end

function sample!(mode,data,f,columns,order,sx,sy,prefix,call)
    spans = META.spans
    @assert matches(spans,order.order,f.column_order)
    @assert columns == 1:length(data)
    diagonal = K.CACHE.diagonal
    @assert all(j -> !iszero(diagonal[order.order[j]]),1:prefix)
    n = length(data)
    expected = F.Output(ntuple(_ -> Vector{Float64}(undef,n),4)...)
    result = F.Output(ntuple(_ -> Vector{Float64}(undef,n),4)...)
    trial = copy(data)
    F.fused!(mode,trial,f.upper,columns,order,sx,sy,diagonal,f.column_order,prefix,expected)
    args = (mode,f,columns,order,sx,sy,diagonal,prefix,result,spans)
    for fast in (false,true)
        timed!(mode,copyto!(trial,data),args[2:end]...,fast)
        @assert same_output(expected,result)
    end
    pairs = [measure!(trial,data,args,expected,arms) for arms in ((false,true),(true,false))]
    ref_alloc = @allocated timed!(mode,copyto!(trial,data),args[2:end]...,false)
    new_alloc = @allocated timed!(mode,copyto!(trial,data),args[2:end]...,true)
    @assert same_output(expected,result)
    push!(SAMPLES,Dict("call"=>call,"age"=>length(f.updates),"columns"=>n,"prefix"=>prefix,
        "contiguous_slots"=>covered_slots(spans,prefix),"spans"=>length(spans),"pairs_ns"=>pairs,
        "reference_bytes"=>ref_alloc,"candidate_bytes"=>new_alloc))
    if length(SAMPLES) % SAMPLES_PER_WINDOW == 0
        println("CONTIGUOUS SAMPLES ",length(SAMPLES)," through paired call ",call)
        flush(stdout)
    end
    return nothing
end

function observe!(ready,mode,data,f,columns,order,sx,sy,audit)
    ACTIVE[] || return nothing
    call = (CALLS[] += 1)
    bin = window(call)
    COUNTS[1,bin] += 1
    if ready && !audit
        started = time_ns()
        change = maintain!(META,f,order)
        COUNTS[6,bin] += time_ns()-started
        COUNTS[2,bin] += 1
        COUNTS[3,bin] += change == 0
        COUNTS[4,bin] += change == 2
        COUNTS[5,bin] += change == 1
        COUNTS[8,bin] = max(COUNTS[8,bin],length(META.spans))
        COUNTS[9,bin] = max(COUNTS[9,bin],sizeof(META.spans.ref.mem))
        offset = (call-1) % WIDTH
        if offset % STRIDE == 0 && offset ÷ STRIDE < SAMPLES_PER_WINDOW
            sample!(mode,data,f,columns,order,sx,sy,F.PREFIX[],call)
        end
    end
    return nothing
end

function report()
    return Dict("repeats"=>REPEATS,"min_span"=>MIN_SPAN,"window_width"=>WIDTH,
        "samples_per_window"=>SAMPLES_PER_WINDOW,"stride"=>STRIDE,"samples"=>SAMPLES,
        "windows"=>[Dict(key=>COUNTS[j,w] for (j,key) in enumerate(KEYS)) for w in 1:WINDOWS])
end

end
