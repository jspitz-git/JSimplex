include("loader.jl")

const DIAG = joinpath(pwd(),"diagnostics")
const FULL = joinpath(DIAG,"ft-paired-permutation-full")
parsefile(file) = Meta.parseall(read(file,String))
moddef(file,name) = only(x for x in parsefile(file).args if
    Meta.isexpr(x,:module) && x.args[2] == name)
method(mod,sig) = only(x for x in mod.args[end].args if Meta.isexpr(x,:function) && x.args[1] == sig)
clean(x) = x
clean(x::Expr) = Expr(x.head,(clean(a) for a in x.args if !(a isa LineNumberNode))...)
live=clean(moddef(PermutationIntegration.KERNEL,:PairedPermutation))
trial=clean(parsefile(joinpath(FULL,"kernel.jl")))
# Shared bindings and both eligibility checks must be unchanged.
@assert live.args[end].args[1:5]==trial.args[[1,2,3,6,7]]
dispatch=trial.args[end].args[end]
@assert dispatch.args[1]==:(permute!(arm,d,s,from,to,pos,z))
@assert dispatch.args[end].args[3]==:(arm==5 && return loop!(d,s,from,to,pos,z,Val(false),Val(true)))
# Specialize the measured single-row move and the non-batched loop.
move=trial.args[8].args[end]
@assert move.args[1]==:(move!(d,s,from,to,pos,z,i,::Val{fuse}) where fuse)
m=move.args[end].args
@assert m[5].head==:if && m[5].args[1]===:fuse
store,ret=m[5].args[2].args
@assert ret==clean(:(return v,(@inbounds pos[k])==i))
loop=trial.args[9]
@assert loop.args[1]==:(loop!(d,s,from,to,pos,z,::Val{batch},fuse::Val{write}) where {batch,write})
b=loop.args[end].args
@assert b[1:5]==[:(c=bad=S.Zero),:(zx=zy=UInt64(0)),:(count=0),:(n=length(d)),:(ok=write)]
@assert b[6].head==:if && b[6].args[1]===:batch && length(b[6].args)==2
@assert b[7]==clean(:(for i in (batch ? n-n%8+1 : 1):n
    v,valid=move!(d,s,from,to,pos,z,i,fuse)
    ok &= valid
    c,bad=S.reducepair(v,c,bad)
    count+=1
end))
@assert b[8]==:(((bad[1].value|zx)==0,(bad[2].value|zy)==0,count-Int(c[1].value),count-Int(c[2].value),ok))
# With batch=false count is n, both sign masks are zero and write=true.
expected=clean(:(function permute!(d,s,from,to,pos,z)
    c=bad=S.Zero
    n=length(d)
    ok=true
    for i in 1:n
        $(m[1:4]...)
        $store
        ok &= (@inbounds pos[k])==i
        c,bad=S.reducepair(v,c,bad)
    end
    (bad[1].value==0,bad[2].value==0,n-Int(c[1].value),n-Int(c[2].value),ok)
end))
@assert expected==method(live,:(permute!(d,s,from,to,pos,z)))

# Run the actual measured transformation on the same input syntax, then
# remove only the timers, the prefix oracle and the constant arm selector.
trial_worker=moddef(joinpath(FULL,"worker.jl"),:RhsWorker)
Core.eval(Main,method(trial_worker,:(instrument!(kernel))))
pair=moddef(joinpath(DIAG,"ft-ftran-history-integrated/reproduce/paired.jl"),:PackedPair)
kernel=method(pair,:(kernel!(mode,out,s,f,a,b,scratch)))
timed=clean(instrument!(deepcopy(kernel)))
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
function specialize(x)
    x==:(Main.TimedPerm) && return :(Main.PairedPermutation)
    x isa Expr || return x
    if x.head===:&& && x.args[1]==:(Main.TimedPerm.FUSED)
        return specialize(x.args[2])
    elseif x.head===:call && x.args[1]==:(Main.TimedPerm.permute!)
        @assert popat!(x.args,2)==5
    end
    Expr(x.head,map(specialize,x.args)...)
end
@assert specialize(timed)==clean(PermutationIntegration.patch(deepcopy(kernel)))
module SparseElimination end
sparse = moddef(joinpath(DIAG,"ft-sparse-elimination-integrated/reproduce/sparse-elimination.jl"),:SparseElimination)
for name in (:replace_site,:replace_checked)
    fn = only(x for x in sparse.args[end].args if Meta.isexpr(x,:function) && x.args[1].args[1] == name)
    Core.eval(SparseElimination,fn)
end
fusion=moddef(joinpath(SwapBoundaryIntegration.PREVIOUS,"fusion.jl"),:PairedUpperFusion)
original=PostGuardIntegration.map_fusion(deepcopy(fusion))
updated=PermutationIntegration.map_fusion(deepcopy(fusion))
steps=method(original,:(install!())).args[end].args
i=only(findall(==(:(Core.eval(P,kernel))),steps))
insert!(steps,i,:(kernel = Main.PermutationIntegration.patch(kernel)))
@assert clean(original)==clean(updated)
println("Verified the measured fused permutation, inverse test, original fallback and insertion.")
