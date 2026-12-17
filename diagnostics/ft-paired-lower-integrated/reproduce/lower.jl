module PairedLower

const P = Main.PackedPair
const A = Main.AdaptiveFtran

mutable struct Index
    cols::Vector{Int}
    proof::Union{Nothing,A.Proof}
end
Index() = Index(Int[],nothing)

# One reusable buffer per task. The proof holds only weak references to L.
const index = Base.OncePerTask(Index)
const SUPPORTED = isdefined(A,:proof_matches)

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

function rebuild!(idx,L,n,proof)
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
    return nothing
end

function indexed!(idx,mode,data,L,sx,sy,f)
    n = length(data)
    proof = get(A.PROOFS,f,nothing)
    # A proof holds only weak references to the three CSC arrays. A new
    # proof after invalidation always triggers a rebuild, even at equal nnz.
    if isnothing(proof) || !proof.ok || !A.proof_matches(proof,L,n) ||
       length(L.nzval)-n > min(n÷8,65536)
        return P.lower!(mode,data,L,sx,sy)
    end
    idx.proof === proof || rebuild!(idx,L,n,proof)
    for j in idx.cols
        apply_column!(mode,data,L,sx,sy,j)
    end
    return nothing
end

@inline function solve!(mode,data,L,sx,sy,ok,f)
    if !ok || A.AUDIT || !SUPPORTED || !(mode isa Val{false}) || !(data isa Vector{P.Lane})
        return P.lower!(mode,data,L,sx,sy)
    end
    return indexed!(index(),mode,data,L,sx,sy,f)
end

end
