include("loader.jl")
const D=joinpath(pwd(),"diagnostics")
include(joinpath(D,"ft-sparse-elimination-integrated/reproduce/sparse-elimination.jl"))
const S=SingleBlockIntegration
const R=joinpath(D,"ft-single-upper-block-screen")
const T=joinpath(D,"ft-single-upper-block-full")
const H=joinpath(D,"ft-ftran-history-integrated/reproduce/adaptive.jl")
clean(x)=x
clean(x::Expr)=Expr(x.head,(clean(a) for a in x.args if !(a isa LineNumberNode))...)
parsefile(path)=clean(Meta.parseall(read(path,String)))

# Select Val(2) in the benchmark. Only fold the fixed switches and remove
# the unreachable alternatives. Compare all remaining instructions as syntax.
specialize=Main.SparseElimination.replace_checked
function fixed_kernel()
    src=parsefile(joinpath(R,"kernel.jl")).args
    @assert length(src)==11 && src[1].args[1].args[2].args[3]=="block4"
    @assert [x.head for x in src]==[:const,:const,:macrocall,:macrocall,:macrocall,
        :function,:macrocall,:macrocall,:macrocall,:function,:function]
    ex=Expr(:toplevel,src[3],src[4],src[7],src[9],src[10],src[11])
    divide=ex.args[4].args[end]
    @assert divide.args[1]==:(divide4(a,b,c,e,d1,d2,d3,d4,::Val{K}) where K)
    divide.args[1]=:(divide4(a,b,c,e,d1,d2,d3,d4))
    choices=popfirst!(divide.args[end].args)
    @assert Meta.isexpr(choices,:if,3) && choices.args[1]==:(K==3)
    @assert Meta.isexpr(choices.args[3],:elseif,2)
    @assert choices.args[3].args[1] in (:(K==4),Expr(:block,:(K==4)))
    ex=specialize(ex,:(blocks!(out,x,dest,order,cache,p,spans,kind)),
                     :(blocks!(out,x,dest,order,cache,p,spans)))
    ex=specialize(ex,:(divide4(x[j],x[j-1],x[j-2],x[j-3],d1,d2,d3,d4,kind)),
                     :(divide4(x[j],x[j-1],x[j-2],x[j-3],d1,d2,d3,d4)))
    ex=specialize(ex,:(candidate!(out,x,f,cols,order,sparse,::Val{M}) where M),
                     :(solve!(out,x,f,cols,order,sparse)))
    ex=specialize(ex,clean(:(if (M==5 || M==6 || (M==7 && sparse)) && direct_ok(out,x,f,cols,order)
        if M==6
            tail32!(x,f.upper,cols,order,sparse,0)
        else
            T.tail!(x,f.upper,cols,order,sparse,0)
        end
    else
        Main.AdaptiveFtran.upper!(x,nothing,f,cols,order,sparse)
    end)),:(Main.AdaptiveFtran.upper!(x,nothing,f,cols,order,sparse)))
    ex=specialize(ex,clean(:(if M==1 || M==8
        tail32!(x,f.upper,cols,order,sparse,p)
    else
        T.tail!(x,f.upper,cols,order,sparse,p)
    end)),:(T.tail!(x,f.upper,cols,order,sparse,p)))
    specialize(ex,clean(:(if (2<=M<=4) || M==7 || M==8
        todo=blocks!(out,x,dest,order,cache,p,spans,Val(M>=7 ? 2 : M))
    else
        todo=T.prefix_spans!(out,x,dest,order,cache,p,spans)
    end)),:(todo=blocks!(out,x,dest,order,cache,p,spans)))
end
@assert fixed_kernel()==parsefile(joinpath(@__DIR__,"block4.jl"))
# Exercise the exact measured insertion and remove only the two clock reads
# and prefix counters. Check that the nonphysical branch survives unchanged.
timed=only(x for x in Meta.parseall(read(joinpath(T,"timing.jl"),String)).args if Meta.isexpr(x,:module))
method(sig)=only(x for x in timed.args[end].args if Meta.isexpr(x,:function) && x.args[1]==sig)
module SingleTimed
const USE=true
end
Core.eval(SingleTimed,method(:(finish!(ex))))
Core.eval(SingleTimed,method(:(count_prefix(ex))))
counted=parsefile(joinpath(R,"kernel.jl")).args[end]
check=clean(SingleTimed.count_prefix(deepcopy(counted)))
counters=Any[clean(quote
    Main.SingleTimed.PREFIX[]=p
    Main.SingleTimed.SPAN[]=false
    Main.SingleTimed.LATE[]=false
end),:(Main.SingleTimed.PREFIX[]=0),:(Main.SingleTimed.SPAN[]=true),
    :(Main.SingleTimed.LATE[]=true),:(Main.SingleTimed.LATE[]=true)]
function strip_counters!(x)
    x isa Expr || return
    if Meta.isexpr(x,:block)
        filter!(x.args) do statement
            i=findfirst(==(statement),counters)
            isnothing(i) && return true
            deleteat!(counters,i)
            false
        end
    end
    foreach(strip_counters!,x.args)
end
strip_counters!(check)
@assert isempty(counters) && check==counted

source=:(function _finish_triangular_forward!(destination,factor,prepared,n)
    Main.AdaptiveFtran.ENABLED || return _af_saved_finish!(destination,factor,prepared,n)
    if isnothing(order)
        original()
    else
        prepare()
        Main.AdaptiveFtran.upper!(factor.work,nothing,factor,af_columns,order,af_safe)
        for column in 1:n
            destination[factor.column_order[column]]=factor.work[order.order[column]]
        end
    end
    return destination
end)
instrumented=clean(SingleTimed.finish!(deepcopy(source)))
branch=only(x for x in instrumented.args[end].args if Meta.isexpr(x,:if)).args[end].args
@assert branch==[:(prepare()),clean(quote
    local upper_start=time_ns()
    Main.SingleTimed.candidate!(destination,factor.work,factor,af_columns,order,af_safe,Val(2))
    Main.SingleTimed.U_NS[]=Int(time_ns()-upper_start)
end)]
for oracle in (false,true)
    expected=deepcopy(instrumented)
    path=only(x for x in expected.args[end].args if Meta.isexpr(x,:if)).args[end].args
    path[2]=oracle ? :(Main.SingleBlockIntegration.checked!(destination,factor.work,factor,af_columns,order,af_safe)) :
                     :(Main.SingleBlockIntegration.solve!(destination,factor.work,factor,af_columns,order,af_safe))
    @assert clean(S.patch(deepcopy(source),oracle))==expected
    @assert occursin("single_upper_stage_only",string(S.finish_loader(H,oracle)))
end
println("Verified block4 specialization, measured insertion, guards and saved fallback.")
