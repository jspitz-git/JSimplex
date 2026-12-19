module PairedRhsSimd
const P = Main.PackedPair
const R = Main.PairedRhs
const U2 = NTuple{2,VecElement{UInt64}}
const Zero = (VecElement(UInt64(0)),VecElement(UInt64(0)))

# Two independent lanes. Keep the two exact zero counts and unsafe flags.
# Left shift discards the sign. The unsigned cutoff is 0xffe0000000000000
# (twice the bit pattern of +Inf). Compare -0.0 before discarding its sign.
@inline function reducepair(v::P.Lane,c::U2,bad::U2)
    counts=Base.llvmcall("""
        %u = bitcast <2 x double> %0 to <2 x i64>
        %abs = shl <2 x i64> %u, <i64 1, i64 1>
        %iszero = icmp eq <2 x i64> %abs, zeroinitializer
        %mask = sext <2 x i1> %iszero to <2 x i64>
        %result = sub <2 x i64> %1, %mask
        ret <2 x i64> %result
    """,U2,Tuple{P.Lane,U2},v,c)
    unsafe=Base.llvmcall("""
        %u = bitcast <2 x double> %0 to <2 x i64>
        %abs = shl <2 x i64> %u, <i64 1, i64 1>
        %nonfinite = icmp uge <2 x i64> %abs, <i64 -9007199254740992, i64 -9007199254740992>
        %negzero = icmp eq <2 x i64> %u, <i64 -9223372036854775808, i64 -9223372036854775808>
        %bits = or <2 x i1> %negzero, %nonfinite
        %mask = sext <2 x i1> %bits to <2 x i64>
        %result = or <2 x i64> %mask, %1
        ret <2 x i64> %result
    """,U2,Tuple{P.Lane,U2},v,bad)
    return counts,unsafe
end

@inline function ready(data,base,a,b)
    n=length(data)
    R.eligible(Val(false),data,a,b) && !base.divide_scaling && length(a)==length(b)==length(base.row_order)==length(base.scaling)==n &&
        base.row_order isa Vector{Int} && base.scaling isa Vector{Float64}
end

# One range check per permuted row suffices for all three equally sized inputs.
@inline function checked(order,i,sc)
    j=order[i]
    checkbounds(sc,j)
    j
end
@inline function readpair(j,a,b,sc)
    @inbounds begin
        scale=sc[j]
        P.pack(a[j]*scale,b[j]*scale)
    end
end

function pairs!(data,base,a,b)
    n=length(data)
    order=base.row_order
    sc=base.scaling
    c=bad=Zero
    for i in eachindex(data)
        j=checked(order,i,sc)
        v=readpair(j,a,b,sc)
        data[i]=v
        c,bad=reducepair(v,c,bad)
    end
    return bad[1].value==0,bad[2].value==0,n-Int(c[1].value),n-Int(c[2].value)
end

# The existing outer guard is unchanged. For division, unsupported layouts
# or a different architecture, use the previous scalar preparation.
@inline function prepare!(data,base,a,b)
    use_simd=ready(data,base,a,b) && Sys.ARCH === :aarch64
    return use_simd ? pairs!(data,base,a,b) : R.prepare!(data,base,a,b)
end
end
