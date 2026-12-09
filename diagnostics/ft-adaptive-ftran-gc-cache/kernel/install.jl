include("common.jl")
const FactoryCounts=zeros(Int,3)
const ModeFailures=Ref(0)
const LastType=Ref{Union{Nothing,DataType}}(nothing)
const MODE_KIND=ARM=="hh" ? :huangfu_hall : :forrest_tomlin
if ARM=="prototype"
 Base.include(JS,joinpath(@__DIR__,"direct.jl"))
 include("chain.jl");include("joint.jl");ChainFT.ENABLED[]=false
end
function expected_factor(f)
 if ARM=="ft"
  return f isa JS.ForrestTomlinFactorization{Float64,JS.UMFPACKBackend} &&
   f.base.pivot_policy===JS._NATIVE_PIVOT_DEFAULT && isnothing(f.sparse)
 elseif ARM=="hh"
  return f isa JS.HuangfuHallFactorization{Float64,JS.Float64UMFPACK,:native} &&
   (isnothing(f.refactor_workspace)||f.refactor_workspace isa JS.Float64UMFPACK)
 else
  return f isa ChainFT.Factor && f.joint.enabled==Main.BtranReuse.ENABLED && f.base isa JS.TrialLowerBackend &&
   isnothing(f.base.fallback) && isnothing(f.base.diagonal) && !f.base.normalize_requested && isnothing(f.sparse)
 end
end
function modecheck!(f,kind)
 if !expected_factor(f);ModeFailures[]+=1;error("Unexpected actual factor/backend mode");end
 LastType[]=typeof(f)
 FactoryCounts[kind===:construct ? 1 : kind===:refactor ? 2 : 3]+=1;f
end
const BODY_CHECKS=Dict{String,Bool}()
function original_expression(file,name,select)
 root=Meta.parseall(read(joinpath(dirname(pathof(JS)),file*".jl"),String));found=Expr[]
 for ex in root.args
  ex isa Expr && ex.head in (:function,:(=)) && ex.args[1] isa Expr||continue
  sig=ex.args[1]
  while sig isa Expr && sig.head in (:where,:(::));sig=sig.args[1];end
  sig isa Expr && sig.head===:call && sig.args[1]===name && select(ex)&&push!(found,ex)
 end
 only(found)
end
function clone_exact!(file,name,newname,select)
 original=original_expression(file,name,select);ex=deepcopy(original)
 signature(ex).args[1]=newname
 @assert isequal(ex.args[2],original.args[2])
 BODY_CHECKS[string(newname)]=true;Core.eval(JS,ex)
end
# Replace the RED scaffold with actual post-return observations only.
function install!()
 if ARM=="prototype"
  @eval ChainFT check!(f,kind)=Main.modecheck!(f,kind)
  @eval JS function _basis_factorization(B::AbstractMatrix{Float64},options::SolverOptions{Float64,:forrest_tomlin,:native})
   @assert options.simplex_strategy===:legacy
   f=Main.ChainFT.Factor(Main.ChainFT.Owner(_trial_direct_factor(ForrestTomlinFactorization,B)))
   Main.modecheck!(f,:construct)
  end
  BODY_CHECKS["prototype_pinned_unchanged"]=true
 else
  @assert !isdefined(JS,:TrialLowerBackend) && !isdefined(Main,:ChainFT)
  clone_exact!("factorization",:_basis_factorization,:_production_saved_factory,
   ex->occursin("options::SolverOptions",string(ex.args[1])))
  if ARM=="ft"
   clone_exact!("triangular_factorization",:refactorize!,:_production_saved_ft_refactor!,
    ex->ex.head===:(=) && occursin("factor::AbstractTriangularBasisFactorization",string(ex.args[1])))
   clone_exact!("triangular_factorization",:copy_basis_factorization,:_production_saved_ft_copy,
    ex->occursin("factor::ForrestTomlinFactorization",string(ex.args[1])))
   @eval JS begin
    function refactorize!(f::ForrestTomlinFactorization{Float64,UMFPACKBackend},B::AbstractMatrix{Float64})
     r=_production_saved_ft_refactor!(f,B);Main.modecheck!(r,:refactor);r
    end
    function copy_basis_factorization(f::ForrestTomlinFactorization{Float64,UMFPACKBackend})
     r=_production_saved_ft_copy(f);Main.modecheck!(r,:copy);r
    end
   end
  else
   clone_exact!("huangfu_hall_factorization",:refactorize!,:_production_saved_hh_refactor!,
    ex->occursin("f::HuangfuHallFactorization",string(ex.args[1])))
   clone_exact!("huangfu_hall_factorization",:copy_basis_factorization,:_production_saved_hh_copy,
    ex->occursin("f::HuangfuHallFactorization",string(ex.args[1])))
   @eval JS begin
    function refactorize!(f::HuangfuHallFactorization{Float64,Float64UMFPACK,:native},B::AbstractMatrix{Float64})
     r=_production_saved_hh_refactor!(f,B);Main.modecheck!(r,:refactor);r
    end
    function copy_basis_factorization(f::HuangfuHallFactorization{Float64,Float64UMFPACK,:native})
     r=_production_saved_hh_copy(f);Main.modecheck!(r,:copy);r
    end
   end
  end
  @eval JS function _basis_factorization(B::AbstractMatrix{Float64},options::SolverOptions{Float64,$(QuoteNode(MODE_KIND)),:native})
   f=_production_saved_factory(B,options);Main.modecheck!(f,:construct);f
  end
 end
 nothing
end
module Certificate
const SHAPES=Dict{Tuple{Int,Int},Vector{Int}}()
function record(w,r)
 d=get!(()->zeros(Int,3),SHAPES,size(w.problem.A));d[1]+=1;d[2]+=r;d[3]=r;nothing
end
end
cert=Meta.parse(definition("dual_simplex","_original_optimality_certified"));saved=deepcopy(cert)
signature(cert).args[1]=:_production_saved_certificate;@assert cert.args[2]==saved.args[2];Core.eval(JS,cert)
BODY_CHECKS["original_certificate_body"]=true
@eval JS function _original_optimality_certified(w::SimplexWorkspace{Float64},p::Vector{Float64};witness=nothing)
 r=_production_saved_certificate(w,p;witness);Main.Certificate.record(w,r);r
end
