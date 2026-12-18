module PairedRhs
const P = Main.PackedPair
const A = Main.AdaptiveFtran

@inline eligible(mode,data,a,b) = !A.AUDIT && mode isa Val{false} &&
    data isa Vector{P.Lane} && a isa Vector{Float64} && b isa Vector{Float64}

# Both zeros are absent from the count. Only positive zero may seed
# the sparse solve. An all-ones exponent rejects both infinities and NaNs.
@inline function seed(x::Float64)
    bits = reinterpret(UInt64,x)
    magnitude = bits & 0x7fffffffffffffff
    return (magnitude < 0x7ff0000000000000) & (bits != 0x8000000000000000), magnitude != 0
end

function prepare!(data,base,a,b,::Val{divide}) where divide
    gx=true; gy=true; nx=0; ny=0
    for row in eachindex(data)
        j=base.row_order[row]
        scale=base.scaling[j]
        x=divide ? a[j]/scale : a[j]*scale
        y=divide ? b[j]/scale : b[j]*scale
        data[row]=P.pack(x,y)
        safe_x,nonzero_x=seed(x)
        safe_y,nonzero_y=seed(y)
        gx &= safe_x; gy &= safe_y
        nx += nonzero_x; ny += nonzero_y
    end
    return gx,gy,nx,ny
end

@inline function prepare!(data,base,a,b)
    return base.divide_scaling ? prepare!(data,base,a,b,Val(true)) :
                                 prepare!(data,base,a,b,Val(false))
end
end
