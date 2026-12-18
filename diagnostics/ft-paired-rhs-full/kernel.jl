const P = Main.PackedPair
const A = Main.AdaptiveFtran
const B = Main.PairedLower

# Always use the original seed predicates in the control arm.
@inline function seed(x,::Val{false})
    return A.seed_safe(x), !iszero(x)
end
@inline function seed(x::Float64,::Val{true})
    bits = reinterpret(UInt64,x)
    magnitude = bits & 0x7fffffffffffffff
    return (magnitude < 0x7ff0000000000000) & (bits != 0x8000000000000000), magnitude != 0
end

function prepare!(data,base,a,b,::Val{divide},bitwise) where divide
    gx=true; gy=true; nx=0; ny=0
    for row in eachindex(data)
        j=base.row_order[row]
        scale=base.scaling[j]
        x=divide ? a[j]/scale : a[j]*scale
        y=divide ? b[j]/scale : b[j]*scale
        data[row]=P.pack(x,y)
        safe_x,nonzero_x=seed(x,bitwise)
        safe_y,nonzero_y=seed(y,bitwise)
        gx &= safe_x; gy &= safe_y
        nx += nonzero_x; ny += nonzero_y
    end
    return gx,gy,nx,ny
end

@inline function prepare!(data,base,a,b,bitwise)
    return base.divide_scaling ? prepare!(data,base,a,b,Val(true),bitwise) :
                                 prepare!(data,base,a,b,Val(false),bitwise)
end

