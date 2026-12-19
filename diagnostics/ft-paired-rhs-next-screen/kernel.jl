const P = Main.PackedPair
const R = Main.PairedRhs
const U2 = NTuple{2,VecElement{UInt64}}
const Zero = (VecElement(UInt64(0)),VecElement(UInt64(0)))

# Two independent lanes. Keep the two exact zero counts and unsafe flags.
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

function zeros4!(data,base,a,b)
    W=4
    n=length(data)
    order=base.row_order
    sc=base.scaling
    nx=ny=0
    gx=gy=true
    i=1
    while i<=n-W+1
        start=i
        js=ntuple(q->checked(order,start+q-1,sc),Val(W))
        v=ntuple(q->readpair(js[q],a,b,sc),Val(W))
        for q in 1:W
            @inbounds data[i+q-1]=v[q]
        end
        ax=ay=UInt64(0)
        for q in 1:W
            ax |= reinterpret(UInt64,P.firstlane(v[q]))
            ay |= reinterpret(UInt64,P.secondlane(v[q]))
        end
        if (ax|ay)<<1 == 0
            gx &= ax==0; gy &= ay==0
        else
            for q in 1:W
                okx,xx=R.seed(P.firstlane(v[q])); oky,yy=R.seed(P.secondlane(v[q]))
                gx &= okx; gy &= oky; nx+=xx; ny+=yy
            end
        end
        i+=W
    end
    for row in i:n
        j=checked(order,row,sc)
        t=readpair(j,a,b,sc)
        data[row]=t
        okx,xx=R.seed(P.firstlane(t)); oky,yy=R.seed(P.secondlane(t))
        gx &= okx; gy &= oky; nx+=xx; ny+=yy
    end
    return gx,gy,nx,ny
end


function pairs!(::Val{kind},data,base,a,b) where kind
    n=length(data)
    order=base.row_order
    sc=base.scaling
    nx=ny=0
    gx=gy=true
    c=bad=Zero
    for i in eachindex(data)
        if kind===:basic
            j=order[i]
            scale=sc[j]
            v=P.pack(a[j]*scale,b[j]*scale)
        else
            j=checked(order,i,sc)
            v=readpair(j,a,b,sc)
        end
        data[i]=v
        if kind===:bounds
            okx,xx=R.seed(P.firstlane(v)); oky,yy=R.seed(P.secondlane(v))
            gx &= okx; gy &= oky; nx+=xx; ny+=yy
        else
            c,bad=reducepair(v,c,bad)
        end
    end
    if kind===:bounds
        return gx,gy,nx,ny
    end
    return bad[1].value==0,bad[2].value==0,n-Int(c[1].value),n-Int(c[2].value)
end

# Called only through the installed eligibility guard. In particular, keep
# the original path for audits, non-vector inputs and scaling by division.
@inline function input!(arm,data,base,a,b)
    if arm<=2 || !ready(data,base,a,b) || Sys.ARCH !== :aarch64
        return R.prepare!(data,base,a,b)
    end
    arm==3 && return pairs!(Val(:bounds),data,base,a,b)
    arm==4 && return pairs!(Val(:basic),data,base,a,b)
    arm==5 && return pairs!(Val(:merged),data,base,a,b)
    arm==6 && return zeros4!(data,base,a,b)
    error("Unknown arm")
end
