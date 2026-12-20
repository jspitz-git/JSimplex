module TimedRhs
include("kernel.jl")
const WIDTH=24000
const elapsed=zeros(UInt64,8)
const calls=Ref(0)
const applied=Ref(0)
const divides=Ref(0)
const rows=Ref(0)
const checks=Ref(0)
const ARM=get(ENV,"FT_RHS_ARM","fixed")
const FIXED=ARM=="fixed"
const VERIFY=parse(Int,get(ENV,"FT_RHS_LIMIT","0"))>0
@assert FIXED || ARM=="reference"
function reset!()
    fill!(elapsed,0)
    calls[]=applied[]=divides[]=rows[]=checks[]=0
    return nothing
end
@inline function record!(t,used,divide,n)
    i=calls[]
    elapsed[min(8,1+i÷WIDTH)]+=t
    calls[]=i+1
    applied[]+=used
    divides[]+=divide
    rows[]+=n
    nothing
end
function check!(data,base,a,b,flags)
    expected=similar(data)
    @assert S.prepare!(expected,base,a,b) === flags
    @assert reinterpret(UInt64,expected) == reinterpret(UInt64,data)
    checks[]+=1
    nothing
end

# The installed outer eligibility check and the original loop stay in place.
# Only the prechecked packed Float64 path is timed. Include all extra guards.
@inline function prepare!(data,base,a,b)
    t=time_ns()
    use_fixed=FIXED && Sys.ARCH === :aarch64 && S.ready(data,base,a,b)
    flags=use_fixed ? fixed!(data,base,a,b,Val(false)) : S.prepare!(data,base,a,b)
    record!(time_ns()-t,use_fixed,base.divide_scaling,length(data))
    VERIFY && check!(data,base,a,b,flags)
    return flags
end
report()=Dict("arm"=>ARM,"calls"=>calls[],"applied"=>applied[],"divides"=>divides[],
              "rows"=>rows[],"checks"=>checks[],"width"=>WIDTH,
              "window_ns"=>Int.(elapsed),"total_ns"=>Int(sum(elapsed)))
end
