module TimedRhs
include("kernel.jl")
const WIDTH=24000
const elapsed=zeros(UInt64,8)
const calls=Ref(0)
const applied=Ref(0)
const divides=Ref(0)
const rows=Ref(0)
const checks=Ref(0)
const ARM=get(ENV,"FT_RHS_ARM","post_guard")
const POST=ARM=="post_guard"
const VERIFY=parse(Int,get(ENV,"FT_RHS_LIMIT","0"))>0
@assert POST || ARM=="reference"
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
    @assert F.prepare!(expected,base,a,b) === flags
    @assert reinterpret(UInt64,expected) == reinterpret(UInt64,data)
    checks[]+=1
    nothing
end

# The installed outer eligibility check and the original loop stay in place.
# Only the prechecked packed Float64 path is timed. Include all extra guards.
@inline function prepare!(data,base,a,b)
    t=time_ns()
    # Same selector as input!(5,...). Count the branch without a second sample.
    used=false
    if POST && F.ready(data,base,a,b)
        used=sparse_input(a,b)
        flags=used ? sparse!(data,base,a,b,Val(false)) : F.fixed!(data,base,a,b)
    else
        flags=F.prepare!(data,base,a,b)
    end
    record!(time_ns()-t,used,base.divide_scaling,length(data))
    VERIFY && check!(data,base,a,b,flags)
    return flags
end
report()=Dict("arm"=>ARM,"calls"=>calls[],"applied"=>applied[],"divides"=>divides[],
              "rows"=>rows[],"checks"=>checks[],"width"=>WIDTH,
              "window_ns"=>Int.(elapsed),"total_ns"=>Int(sum(elapsed)))
end
