const ARMS = ["reference", "control", "empty", "block16", "block64", "block256", "twolevel", "index"]
const P = Main.PackedPair
const A = Main.AdaptiveFtran

mutable struct Index
    cols::Vector{Int}
    proof::Union{Nothing,A.Proof}
    builds::Int
    build_ns::UInt64
    maxcols::Int
    fallback::Int
end
Index()=Index(Int[],nothing,0,0,0,0)

# The existing proof ensures one unit diagonal in every column. Its CSC
# pointer difference equals the block width iff there are no other entries.
@inline function diagonal_only(L,j,last)
    @inbounds return L.colptr[last+1]-L.colptr[j] == last-j+1
end

@inline function apply_column!(mode,data,L,sx,sy,j)
    @inbounds begin
        start = L.colptr[j]+1
        stop = L.colptr[j+1]-1
        start > stop && return nothing
        values = data[j]
        ax = !sx || !iszero(P.firstlane(values))
        ay = !sy || !iszero(P.secondlane(values))
        if ax && ay
            P.lower_column!(mode,L,data,values,start,stop,Val(4))
        elseif ax
            P.lower_column!(mode,L,data,values,start,stop,Val(2))
        elseif ay
            P.lower_column!(mode,L,data,values,start,stop,Val(3))
        end
    end
    return nothing
end

function blocked!(::Val{a},mode,data,L,sx,sy) where a
    n = length(data)
    if a==3
        for j in 1:n
            apply_column!(mode,data,L,sx,sy,j)
        end
        return nothing
    end
    width = a==4 ? 16 : a==5 ? 64 : 256
    for first in 1:width:n
        last = min(first+width-1,n)
        diagonal_only(L,first,last) && continue
        if a==7
            for head in first:16:last
                tail = min(head+15,last)
                diagonal_only(L,head,tail) && continue
                for j in head:tail
                    apply_column!(mode,data,L,sx,sy,j)
                end
            end
        else
            for j in first:last
                apply_column!(mode,data,L,sx,sy,j)
            end
        end
    end
    return nothing
end

function rebuild!(idx,L,n,proof)
    start = time_ns()
    idx.proof = nothing
    empty!(idx.cols)
    for first in 1:64:n
        last = min(first+63,n)
        diagonal_only(L,first,last) && continue
        for j in first:last
            diagonal_only(L,j,j) || push!(idx.cols,j)
        end
    end
    idx.proof = proof
    idx.builds += 1
    idx.maxcols = max(idx.maxcols,length(idx.cols))
    idx.build_ns += time_ns()-start
    return nothing
end

function indexed!(idx,mode,data,L,sx,sy,f)
    n = length(data)
    proof = get(A.PROOFS,f,nothing)
    # A proof holds only weak references to the three CSC arrays. A new
    # proof after invalidation always triggers a rebuild, even at equal nnz.
    if isnothing(proof) || !proof.ok || !A.proof_matches(proof,L,n) ||
       length(L.nzval)-n > min(n÷8,65536)
        idx.fallback += 1
        return P.lower!(mode,data,L,sx,sy)
    end
    idx.proof === proof || rebuild!(idx,L,n,proof)
    for j in idx.cols
        apply_column!(mode,data,L,sx,sy,j)
    end
    return nothing
end

@inline function solve!(arm::Val{a},idx,mode,data,L,sx,sy,ok,f) where a
    if a<=2 || !ok || A.AUDIT || !(mode isa Val{false}) || !(data isa Vector{P.Lane})
        return P.lower!(mode,data,L,sx,sy)
    elseif a==8
        return indexed!(idx,mode,data,L,sx,sy,f)
    else
        return blocked!(arm,mode,data,L,sx,sy)
    end
end
