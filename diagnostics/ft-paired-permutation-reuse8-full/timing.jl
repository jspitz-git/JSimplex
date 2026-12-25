module TimedPerm
include("kernel.jl")
const WIDTH=24000
const ARM=ENV["FT_PERM_ARM"]
const REUSE=ARM=="reuse8"
const reused=zeros(Int,8)
@assert (REUSE && ARMS[5]==ARM) || ARM=="reference"
const calls=Ref(0)
const applied=Ref(0)
const checks=Ref(0)
const rows=Ref(0)
const perm=zeros(UInt64,8)
const pair=zeros(UInt64,8)
const ACTIVE=Ref(false)
function reset!()
    fill!(reused,0);fill!(perm,0);fill!(pair,0)
    calls[]=applied[]=checks[]=rows[]=0
    ACTIVE[]=true
    nothing
end
@inline function record!(p,t,fused,used,n)
    ACTIVE[] || return nothing
    i=calls[]
    w=min(8,1+i÷WIDTH)
    perm[w]+=p
    pair[w]+=t
    calls[]=i+1
    applied[]+=fused
    reused[w]+=used
    rows[]+=n
    nothing
end
# This independent scalar check is enabled only during the short candidate test.
function check!(d,s,from,to,entry,flags)
    ACTIVE[] || return nothing
    gx=gy=true; nx=ny=0
    for i in eachindex(s)
        v=s[from[i]]
        x=P.firstlane(v); y=P.secondlane(v)
        dst=d[to[i]]
        @assert reinterpret(UInt64,P.firstlane(dst))==reinterpret(UInt64,x)==reinterpret(UInt64,entry.spike[i])
        @assert reinterpret(UInt64,P.secondlane(dst))==reinterpret(UInt64,y)
        gx &= A.seed_safe(x); gy &= A.seed_safe(y)
        nx+=!iszero(x); ny+=!iszero(y)
    end
    @assert (gx,gy,nx,ny)===flags
    checks[]+=1
end
report()=Dict("arm"=>ARM,"calls"=>calls[],"applied"=>applied[],"reuse8_calls"=>sum(reused),"reused_windows"=>reused,"rows"=>rows[],"checks"=>checks[],
              "width"=>WIDTH,"permutation_windows_ns"=>Int.(perm),"paired_windows_ns"=>Int.(pair),
              "permutation_ns"=>Int(sum(perm)),"paired_ns"=>Int(sum(pair)))
end
