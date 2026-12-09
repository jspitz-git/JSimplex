const LOWER_PROOF_VERSION=get(ENV,"FT_L_PROOF_VERSION","arrays")
@assert LOWER_PROOF_VERSION in ("wrapper","arrays")
const LOWER_PROOF_FILE=joinpath(@__DIR__,LOWER_PROOF_VERSION=="wrapper" ? "adaptive-reference.jl" : "adaptive.jl")
include(LOWER_PROOF_FILE)
const LOWER_PROOF_SOURCE_CHECKS=Dict{String,Bool}()
function validation_body(text)
 a=first(findfirst(" ok=size(L)==(n,n)",text));b=first(findnext("\n PROOFS[f]=",text,a))
 text[a:prevind(text,b)]
end
@assert validation_body(read(joinpath(@__DIR__,"adaptive-reference.jl"),String))==validation_body(read(joinpath(@__DIR__,"adaptive.jl"),String))
LOWER_PROOF_SOURCE_CHECKS["original_L_validation_loop_byteexact"]=true
