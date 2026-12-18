module TimedRhs
include("kernel.jl")
const WIDTH=24000
const elapsed=zeros(UInt64,8)
const calls=Ref(0)
const applied=Ref(0)
const divides=Ref(0)
const rows=Ref(0)
const checks=Ref(0)
function reset!()
    fill!(elapsed,0)
    calls[]=applied[]=divides[]=rows[]=checks[]=0
    return nothing
end
@inline eligible(mode,data,a,b)= !A.AUDIT && mode isa Val{false} &&
    data isa Vector{P.Lane} && a isa Vector{Float64} && b isa Vector{Float64}
@inline function record!(t,bits,divide,n)
    i=calls[]
    elapsed[min(8,1+i÷WIDTH)]+=t
    calls[]=i+1
    applied[]+=bits
    divides[]+=divide
    rows[]+=n
    nothing
end
# Enabled only in the untimed prefix and in standalone tests.
function check!(data,base,a,b,flags)
    gx=true; gy=true; nx=0; ny=0
    for row in eachindex(data)
        original=base.row_order[row]
        if base.divide_scaling
            x=a[original]/base.scaling[original]
            y=b[original]/base.scaling[original]
        else
            x=a[original]*base.scaling[original]
            y=b[original]*base.scaling[original]
        end
        @assert reinterpret(UInt64,P.firstlane(data[row]))==reinterpret(UInt64,x)
        @assert reinterpret(UInt64,P.secondlane(data[row]))==reinterpret(UInt64,y)
        gx &= A.seed_safe(x); gy &= A.seed_safe(y)
        nx+=!iszero(x); ny+=!iszero(y)
    end
    @assert (gx,gy,nx,ny)===flags
    checks[]+=1
    nothing
end
report()=Dict("arm"=>Main.RhsWorker.ARM,"calls"=>calls[],"applied"=>applied[],
              "divides"=>divides[],"rows"=>rows[],"checks"=>checks[],
              "width"=>WIDTH,"window_ns"=>Int.(elapsed),"total_ns"=>Int(sum(elapsed)))
end
