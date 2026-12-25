include("loader.jl")
const DIAG=joinpath(pwd(),"diagnostics")
const FULL=joinpath(DIAG,"ft-paired-permutation-reuse8-full")
parsefile(file)=Meta.parseall(read(file,String))
moddef(file,name)=only(x for x in parsefile(file).args if Meta.isexpr(x,:module) && x.args[2]==name)
method(mod,sig)=only(x for x in mod.args[end].args if Meta.isexpr(x,:function) && x.args[1]==sig)
clean(x)=x
clean(x::Expr)=Expr(x.head,(clean(a) for a in x.args if !(a isa LineNumberNode))...)

# Select the measured arm, fold its compile-time switches and compare
# every remaining statement, including the fallback and scratch commit.
trial=clean(parsefile(joinpath(FULL,"kernel.jl")))
live=clean(moddef(Reuse8Integration.KERNEL,:PairedPermutationReuse8))
@assert live.args[end].args[1:end-1]==trial.args[[1,2,7,8,10:18...]]
dispatch=trial.args[end].args[end]
@assert dispatch.args[1]==:(permute!(arm,d,s,from,to,pos,z))
@assert dispatch.args[end].args[4]==:(arm==5 && return block!(d,s,from,to,pos,z,Val(8),Val(true)))
block=trial.args[19]
@assert block.args[1]==:(block!(d,s,from,to,pos,z,width::Val{W},::Val{reuse}) where {W,reuse})
function specialize(x)
    x===:reuse && return true
    x===:width && return :(Val(W))
    x isa Expr || return x
    a=x.args
    if x.head==:block
        body=Expr(:block)
        for t in a
            t==:(pd=pointer(d)) && continue
            t==:(reuse || unsafe_store!(pd,v_q,j+q-1)) && continue
            if Meta.isexpr(t,:if) && t.args[1]===:reuse
                append!(body.args,specialize(t.args[2]).args)
            else
                push!(body.args,specialize(t))
            end
        end
        return body
    elseif x.head==:if && a[1] in (:reuse,:(W>1))
        return specialize(a[2])
    elseif x.head==:&& && a[1] in (:reuse,:(W>1))
        return specialize(a[2])
    elseif x.head==:macrocall && a[1]==:(Base.Cartesian.var"@nexprs")
        fn=a[end]
        @assert fn.head==:-> && fn.args[1]==:q
        guard=only(fn.args[2].args)
        @assert guard.head==:if && length(guard.args)==2
        @assert (a[2],guard.args[1]) in ((16,:(q<=W)),(8,:(2q<=W)))
        return Expr(:macrocall,a[1],a[2]÷2,Expr(:->,:q,specialize(guard.args[2])))
    end
    Expr(x.head,map(specialize,a)...)
end
expected_body=specialize(block.args[end])
pushfirst!(expected_body.args,:(W=8))
@assert method(live,:(permute!(d,s,from,to,pos,z))).args[end]==expected_body

const LIMIT=0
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
kernel=FixedPermutationIntegration.patch(PermutationIntegration.patch(method(pair,:(kernel!(mode,out,s,f,a,b,scratch)))))
timed=withenv("FT_PERM_ARM"=>"reuse8") do
    clean(instrument!(deepcopy(kernel)))
end
body=timed.args[end].args
@assert popfirst!(body)==:(paired_start=time_ns())
@assert popat!(body,length(body)-1)==clean(quote
    if !isnothing(order)
        Main.TimedPerm.record!(perm_elapsed,time_ns()-paired_start,fused_save,used_scratch,n)
    end
end)
upper=only(x for x in body if Meta.isexpr(x,:if) && x.args[1]==:(isnothing(order))).args[end].args
section=only(x for x in upper if Meta.isexpr(x,:block) && first(x.args)==:(used_scratch=false)).args
@assert popfirst!(section)==:(used_scratch=false)
@assert popfirst!(section)==:(perm_start=time_ns())
@assert pop!(section)==:(perm_elapsed=time_ns()-perm_start)
expected=SparseElimination.replace_checked(timed,
    :(Main.TimedPerm.permute!(5,upper_data,lower_data,cache.order,order.order,order.positions,entry.spike)),
    :(Main.PairedPermutationReuse8.permute!(upper_data,lower_data,cache.order,order.order,order.positions,entry.spike)))
@assert clean(Reuse8Integration.patch(deepcopy(kernel)))==expected
fusion=moddef(joinpath(SwapBoundaryIntegration.PREVIOUS,"fusion.jl"),:PairedUpperFusion)
original=FixedPermutationIntegration.map_fusion(deepcopy(fusion))
updated=Reuse8Integration.map_fusion(deepcopy(fusion))
steps=method(original,:(install!())).args[end].args
i=only(findall(==(:(Core.eval(P,kernel))),steps))
insert!(steps,i,:(kernel = Main.Reuse8Integration.patch(kernel)))
@assert clean(original)==clean(updated)
println("Verified reuse8 W=8, both checked indirect accesses, inverse, spike fallback and worker registration.")
