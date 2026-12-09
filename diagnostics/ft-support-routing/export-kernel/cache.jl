const AUDIT_WORK=get(ENV,"FT_AUDIT_WORK","0")=="1"
const COUNTS=Dict{Symbol,Int}()
@inline tally(s,n=1)=AUDIT_WORK ? (COUNTS[s]=get(COUNTS,s,0)+n;nothing) : nothing
mutable struct JointCache{T}
 row::Vector{T}
 mu::Vector{T}
 rhs::Vector{T}
 quality::JS.SolveQualityScratch{T,T}
 indices::Vector{Int}
 slot::Int
 age::Int
 valid::Bool
 enabled::Bool
 beta::T
 reason::Symbol
end
const ENABLED=Ref(false)
function JointCache(T,n,enabled=ENABLED[])
 m=enabled ? n : 0
 JointCache(zeros(T,m),zeros(T,m),zeros(T,m),JS.SolveQualityScratch(T,m),Int[],0,-1,false,enabled,zero(T),:unattempted)
end
const POLICY32=JS.NumericalPolicy(Float32;simplex_strategy=:legacy)
const POLICY64=JS.NumericalPolicy(Float64;simplex_strategy=:legacy)
