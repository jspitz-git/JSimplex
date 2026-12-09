include("paired.jl")
const PAIR_LAYOUT=get(ENV,"FT_PAIR_LAYOUT","interleaved")
@assert PAIR_LAYOUT in ("interleaved","separate")
const PAIR_LAYOUT_INTERLEAVED=PAIR_LAYOUT=="interleaved"
if PAIR_LAYOUT_INTERLEAVED
    @eval PairFT function kernel!(out::Vector{Float64},s::State,f,a::Vector{Float64},b::Vector{Float64})
        owned=Main.PackedPair.Scratch(s.packed_before,s.packed_after)
        Main.PackedPair.kernel!(Val(false),out,s,f,a,b,owned)
    end
end
