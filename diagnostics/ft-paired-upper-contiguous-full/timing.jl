module ContiguousFullTiming

const C = Main.ContiguousUpperProbe
const ARM = ENV["FT_CONTIGUOUS_FULL_ARM"]
const ACTIVE = Ref(false)
const PREP_NS = Ref(UInt64(0))
const UPPER_NS = Ref(UInt64(0))
const DIVISION_OUTPUT_NS = Ref(UInt64(0))
const REMAINING_OUTPUT_NS = Ref(UInt64(0))
const PUBLICATION_NS = Ref(UInt64(0))
const MAINTENANCE_NS = Ref(UInt64(0))
const CALLS = Ref(0)
const HITS = Ref(0)
const COLUMNS = Ref(0)
const FUSED_CALLS = Ref(0)
const FUSED_COLUMNS = Ref(0)
const REBUILDS = Ref(0)
const ROTATIONS = Ref(0)
const MAX_SPANS = Ref(0)
const MAX_CAPACITY = Ref(0)
const SMOKE_CHECKS = Ref(0)

@inline function record!(counter,start)
    ACTIVE[] && (counter[] += time_ns()-start)
    return nothing
end

@inline function finish!(start,entered,ready,n,prefix)
    if ACTIVE[]
        UPPER_NS[] += time_ns()-entered
        PREP_NS[] += entered-start
        CALLS[] += 1
        HITS[] += ready
        COLUMNS[] += n
        FUSED_CALLS[] += prefix>0
        FUSED_COLUMNS[] += prefix
    end
    return nothing
end

function published!(f,first)
    start = time_ns()
    C.PUBLICATION[] = (objectid(f),length(f.updates),first)
    record!(PUBLICATION_NS,start)
    return nothing
end

function prepare_spans!(f,order)
    start = time_ns()
    change = C.maintain!(C.META,f,order)
    if ACTIVE[]
        MAINTENANCE_NS[] += time_ns()-start
        REBUILDS[] += change == 2
        ROTATIONS[] += change == 1
        spans = C.META.spans
        MAX_SPANS[] = max(MAX_SPANS[],length(spans))
        MAX_CAPACITY[] = max(MAX_CAPACITY[],sizeof(spans.ref.mem))
    end
    return nothing
end

function smoke_input(data)
    ACTIVE[] && CALLS[] % 97 == 0 ? copy(data) : nothing
end

function smoke_check!(input,mode,f,columns,order,sx,sy,result)
    input === nothing && return nothing
    @assert C.matches(C.META.spans,order.order,f.column_order)
    diagonal = C.K.CACHE.diagonal
    C.K.cached!(mode,input,f.upper,columns,order,sx,sy,diagonal)
    n = length(input)
    expected = C.F.Output(ntuple(_ -> Vector{Float64}(undef,n),4)...)
    C.F.emit!(input,f.column_order,order,expected,1,n)
    @assert C.same_output(result,expected)
    SMOKE_CHECKS[] += 1
    return nothing
end

report() = Dict("arm"=>ARM,"calls"=>CALLS[],"cache_hits"=>HITS[],"columns"=>COLUMNS[],
    "fused_calls"=>FUSED_CALLS[],"fused_columns"=>FUSED_COLUMNS[],
    "prepare_ns"=>Int(PREP_NS[]),"upper_ns"=>Int(UPPER_NS[]),
    "division_output_ns"=>Int(DIVISION_OUTPUT_NS[]),"remaining_output_ns"=>Int(REMAINING_OUTPUT_NS[]),
    "publication_ns"=>Int(PUBLICATION_NS[]),"maintenance_ns"=>Int(MAINTENANCE_NS[]),
    "rebuilds"=>REBUILDS[],"rotations"=>ROTATIONS[],"peak_spans"=>MAX_SPANS[],
    "peak_capacity_bytes"=>MAX_CAPACITY[],"smoke_checks"=>SMOKE_CHECKS[])

end
