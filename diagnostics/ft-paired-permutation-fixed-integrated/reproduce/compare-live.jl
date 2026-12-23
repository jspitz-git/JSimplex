include("loader.jl")
const DIAG=joinpath(pwd(),"diagnostics")
const FULL=joinpath(DIAG,"ft-paired-permutation-fixed-full")
parsefile(file)=Meta.parseall(read(file,String))
moddef(file,name)=only(x for x in parsefile(file).args if Meta.isexpr(x,:module) && x.args[2]==name)
method(mod,sig)=only(x for x in mod.args[end].args if Meta.isexpr(x,:function) && x.args[1]==sig)
clean(x)=x
clean(x::Expr)=Expr(x.head,(clean(a) for a in x.args if !(a isa LineNumberNode))...)

# Specialize the measured arm to W=1. Only the first unrolled move
# and reduction execute, and the final remainder range is empty.
trial=clean(parsefile(joinpath(FULL,"kernel.jl")))
live=clean(moddef(FixedPermutationIntegration.KERNEL,:PairedPermutationFixed))
@assert live.args[end].args[1:2]==trial.args[1:2]
dispatch=trial.args[end].args[end]
@assert dispatch.args[1]==:(permute!(arm,d,s,from,to,pos,z))
@assert dispatch.args[end].args[2]==:(arm==3 && return fixed!(d,s,from,to,pos,z,Val(1)))
indirect=trial.args[9].args[end]
@assert indirect.args[1]==:(indirect!(d,s,pd,ps,pf,pt,pp,pz,i))
move=indirect.args[end].args
@assert move[end]==:((v,unsafe_load(pp,k)==i))
fixed=trial.args[10]
@assert fixed.args[1]==:(fixed!(d,s,from,to,pos,z,::Val{W}) where W)
body=deepcopy(fixed.args[end])
@assert length(body.args)==5
loops=body.args[4].args[end].args
@assert loops[7:end]==clean(quote
    for i in 1:W:n-W+1
        Base.Cartesian.@nexprs 2 q -> if q<=W
            v_q,valid=indirect!(d,s,pd,ps,pf,pt,pp,pz,i+q-1)
            ok &= valid
        end
        Base.Cartesian.@nexprs 2 q -> if q<=W
            c,bad=S.reducepair(v_q,c,bad)
        end
    end
    for i in n-n%W+1:n
        v,valid=indirect!(d,s,pd,ps,pf,pt,pp,pz,i)
        ok &= valid
        c,bad=S.reducepair(v,c,bad)
    end
end).args
splice!(loops,7:8,[clean(:(for i in 1:n
    $(move[1:end-1]...)
    ok &= $(move[end].args[2])
    c,bad=S.reducepair(v,c,bad)
end))])
@assert body==method(live,:(permute!(d,s,from,to,pos,z))).args[end]

# Reapply the timed worker transformation, stripping only timing and prefix checks.
module SparseElimination end
sparse=moddef(joinpath(DIAG,"ft-sparse-elimination-integrated/reproduce/sparse-elimination.jl"),:SparseElimination)
for name in (:replace_site,:replace_checked)
    fn=only(x for x in sparse.args[end].args if Meta.isexpr(x,:function) && x.args[1].args[1]==name)
    Core.eval(SparseElimination,fn)
end
worker=moddef(joinpath(FULL,"worker.jl"),:RhsWorker)
Core.eval(Main,method(worker,:(instrument!(kernel))))
pair=moddef(joinpath(DIAG,"ft-ftran-history-integrated/reproduce/paired.jl"),:PackedPair)
kernel=PermutationIntegration.patch(method(pair,:(kernel!(mode,out,s,f,a,b,scratch))))
timed=withenv("FT_PERM_ARM"=>"fixed") do
    clean(instrument!(deepcopy(kernel)))
end
body=timed.args[end].args
@assert popfirst!(body)==:(paired_start=time_ns())
@assert popat!(body,length(body)-1)==clean(quote
    if !isnothing(order)
        Main.TimedPerm.record!(perm_elapsed,time_ns()-paired_start,fused_save,n)
    end
end)
upper=only(x for x in body if Meta.isexpr(x,:if) && x.args[1]==:(isnothing(order))).args[end].args
section=only(x for x in upper if Meta.isexpr(x,:block) && first(x.args)==:(perm_start=time_ns())).args
popfirst!(section)
@assert pop!(section)==:(Main.TimedPerm.CHECK && Main.TimedPerm.check!(upper_data,lower_data,cache.order,order.order,entry,(gx,gy,nx,ny)))
@assert pop!(section)==:(perm_elapsed=time_ns()-perm_start)
expected=SparseElimination.replace_checked(timed,
    :(Main.TimedPerm.permute!(3,upper_data,lower_data,cache.order,order.order,order.positions,entry.spike)),
    :(Main.PairedPermutationFixed.permute!(upper_data,lower_data,cache.order,order.order,order.positions,entry.spike)))
@assert clean(FixedPermutationIntegration.patch(deepcopy(kernel)))==expected
fusion=moddef(joinpath(SwapBoundaryIntegration.PREVIOUS,"fusion.jl"),:PairedUpperFusion)
original=PermutationIntegration.map_fusion(deepcopy(fusion))
updated=FixedPermutationIntegration.map_fusion(deepcopy(fusion))
steps=method(original,:(install!())).args[end].args
i=only(findall(==(:(Core.eval(P,kernel))),steps))
insert!(steps,i,:(kernel = Main.FixedPermutationIntegration.patch(kernel)))
@assert clean(original)==clean(updated)
println("Verified fixed W=1, both checked indirect accesses, inverse, spike fallback and worker registration.")
