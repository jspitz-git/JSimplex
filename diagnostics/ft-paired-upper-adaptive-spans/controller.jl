module SpanController
const A = Main.AdaptiveSpans
const C = Main.ContiguousUpperProbe
const T = Main.ContiguousFullTiming

# Like the FT experiment's diagonal cache, this belongs to one solve per process.
const WINDOW = A.Window()
const ON_COUNT = Ref(0)
const OFF_COUNT = Ref(0)
const SPAN_CALLS = Ref(0)
const SPAN_COLUMNS = Ref(0)
const CHECKS = Ref(0)

function invalidate!()
    # Ages are nonnegative. -2 also rules out a one-step rotation.
    C.META.age = -2
    C.PUBLICATION[] = (UInt(0),-1,0)
    return nothing
end

function reset!()
    A.reset!(WINDOW)
    invalidate!()
    ON_COUNT[] = OFF_COUNT[] = SPAN_CALLS[] = SPAN_COLUMNS[] = CHECKS[] = 0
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

@inline function publish!(f,first)
    WINDOW.enabled && T.published!(f,first)
    return nothing
end

@inline function prepare!(f,order,prefix)
    T.prepare_spans!(f,order)
    SPAN_CALLS[] += 1
    SPAN_COLUMNS[] += prefix
    return nothing
end

function compare!(input,mode,f,columns,order,sx,sy,result,use_spans)
    input === nothing && return nothing
    if use_spans
        @assert C.matches(C.META.spans,order.order,f.column_order)
    end
    C.K.cached!(mode,input,f.upper,columns,order,sx,sy,C.K.CACHE.diagonal)
    n = length(input)
    expected = C.F.Output(ntuple(_ -> Vector{Float64}(undef,n),4)...)
    C.F.emit!(input,f.column_order,order,expected,1,n)
    @assert C.same_output(result,expected)
    CHECKS[] += 1
    return nothing
end

report() = Dict("on"=>ON_COUNT[], "off"=>OFF_COUNT[], "span_calls"=>SPAN_CALLS[],
    "span_columns"=>SPAN_COLUMNS[], "checks"=>CHECKS[], "enabled"=>WINDOW.enabled,
    "window"=>A.WIDTH, "on_mean"=>A.ON ÷ A.WIDTH, "off_mean"=>A.OFF ÷ A.WIDTH,
    "window_bytes"=>sizeof(WINDOW.lengths))
end
