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

# One CSC slot per stored off-diagonal entry. Always read live rows and values.
mutable struct Flat
    slots::Vector{NTuple{2,Int}}
    proof::Union{Nothing,A.Proof}
end
Flat()=Flat(NTuple{2,Int}[],nothing)
const flat=Base.OncePerTask(Flat)
const single=Base.OncePerTask(B.Index)
function rebuild!(idx::Flat,L,n,proof)
    idx.proof=nothing
    empty!(idx.slots)
    for first in 1:64:n
        last=min(n,first+63)
        B.diagonal_only(L,first,last) && continue
        @inbounds for j in first:last, k in L.colptr[j]+1:L.colptr[j+1]-1
            push!(idx.slots,(j,k))
        end
    end
    idx.proof=proof
    return nothing
end
rebuild!(idx::B.Index,L,n,proof)=B.rebuild!(idx,L,n,proof)

function apply!(idx::Flat,mode,data,L,sx,sy)
    @inbounds for (j,k) in idx.slots
        v=data[j]
        ax=!sx || !iszero(P.firstlane(v))
        ay=!sy || !iszero(P.secondlane(v))
        if ax && ay
            P.apply!(mode,data,L.rowval[k],L.nzval[k],v,Val(4))
        elseif ax
            P.apply!(mode,data,L.rowval[k],L.nzval[k],v,Val(2))
        elseif ay
            P.apply!(mode,data,L.rowval[k],L.nzval[k],v,Val(3))
        end
    end
    nothing
end

function apply!(idx::B.Index,mode,data,L,sx,sy)
    @inbounds for j in idx.cols
        k=L.colptr[j]+1
        if k+1 == L.colptr[j+1]
            v=data[j]
            ax=!sx || !iszero(P.firstlane(v))
            ay=!sy || !iszero(P.secondlane(v))
            if ax && ay
                P.apply!(mode,data,L.rowval[k],L.nzval[k],v,Val(4))
            elseif ax
                P.apply!(mode,data,L.rowval[k],L.nzval[k],v,Val(2))
            elseif ay
                P.apply!(mode,data,L.rowval[k],L.nzval[k],v,Val(3))
            end
        else
            B.apply_column!(mode,data,L,sx,sy,j)
        end
    end
    nothing
end

@inline function candidate!(arm::Val,mode,data,L,sx,sy,ok,f)
    if !ok || A.AUDIT || !B.SUPPORTED || !(mode isa Val{false}) || !(data isa Vector{P.Lane})
        return P.lower!(mode,data,L,sx,sy)
    end
    idx=arm isa Val{3} ? single() : flat()
    n=length(data)
    proof=get(A.PROOFS,f,nothing)
    if isnothing(proof) || !proof.ok || !A.proof_matches(proof,L,n) ||
       length(L.nzval)-n > min(n÷8,65536)
        return P.lower!(mode,data,L,sx,sy)
    end
    idx.proof===proof || rebuild!(idx,L,n,proof)
    return apply!(idx,mode,data,L,sx,sy)
end
