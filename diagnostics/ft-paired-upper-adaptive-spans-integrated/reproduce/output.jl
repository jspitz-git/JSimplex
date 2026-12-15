# Use the measured window and rotation primitives without loading the timing probes.
include(joinpath(pwd(),"diagnostics/ft-paired-upper-adaptive-spans/adaptive.jl"))

module SpanOutput
include(joinpath(pwd(),"diagnostics/ft-paired-upper-contiguous-screen/spans.jl"))
using .ContiguousSpans: Span, rebuild!, rotate!, matches

const F = Main.PairedUpperFusion
const P = Main.PackedPair
const MIN_SPAN = 8

mutable struct Metadata
    spans::Vector{Span}
    order::WeakRef
    destination::WeakRef
    age::Int
end
const META = Metadata(Span[],WeakRef(nothing),WeakRef(nothing),-1)
const PUBLICATION = Ref((UInt(0),-1,0))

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

end

module SpanController
const A = Main.AdaptiveSpans
const C = Main.SpanOutput
# Like the FT experiment's diagonal cache, this belongs to one solve per process.
const WINDOW = A.Window()
const ON_COUNT = Ref(0)
const OFF_COUNT = Ref(0)

function invalidate!()
    # Ages are nonnegative. -2 also rules out a one-step rotation.
    C.META.age = -2
    C.PUBLICATION[] = (UInt(0),-1,0)
    return nothing
end

function reset!()
    A.reset!(WINDOW)
    invalidate!()
    ON_COUNT[] = OFF_COUNT[] = 0
    return nothing
end

@inline function select!(prefix)
    was = WINDOW.enabled
    enabled = A.observe!(WINDOW,prefix)
    if enabled != was
        invalidate!()
        ON_COUNT[] += enabled
        OFF_COUNT[] += was
    end
    return enabled && prefix > 0
end

# shifted() is called inside the certified support and suffix publications.
@inline function publish!(f,first)
    if WINDOW.enabled
        C.PUBLICATION[] = (objectid(f),length(f.updates),first)
    end
    return nothing
end

report() = Dict("on"=>ON_COUNT[], "off"=>OFF_COUNT[], "enabled"=>WINDOW.enabled,
    "window"=>A.WIDTH, "on_mean"=>A.ON ÷ A.WIDTH, "off_mean"=>A.OFF ÷ A.WIDTH,
    "window_bytes"=>sizeof(WINDOW.lengths))
end
