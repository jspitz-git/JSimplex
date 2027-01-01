include("loader.jl")
const D=joinpath(pwd(),"diagnostics")
include(joinpath(D,"ft-sparse-elimination-integrated/reproduce/sparse-elimination.jl"))
const S=SingleTailIntegration
const R=joinpath(D,"ft-single-upper-tail-screen")
const T=joinpath(D,"ft-single-upper-tail-full")
const H=joinpath(D,"ft-ftran-history-integrated/reproduce/adaptive.jl")
clean(x)=x
clean(x::Expr)=Expr(x.head,(clean(a) for a in x.args if !(a isa LineNumberNode))...)
parsefile(path)=clean(Meta.parseall(read(path,String)))

# Select Val(8) and fold only the benchmark's constant switches.
specialize=Main.SparseElimination.replace_checked
function fixed_kernel()
    ex=parsefile(joinpath(R,"kernel.jl"))
    @assert ex.args[1].args[1].args[2].args[9]=="span16x4"
    deleteat!(ex.args,1:2)
    ex=specialize(ex,:(tail!(x,upper,cols,order,sparse,p,::Val{D},::Val{Four}) where {D,Four}),
                     :(tail!(x,upper,cols,order,sparse,p)))
    ex=specialize(ex,:(D>0 && Sys.ARCH===:aarch64 && Sys.WORD_SIZE==64 && slot>p+D),
                     :(Sys.ARCH===:aarch64 && Sys.WORD_SIZE==64 && slot>p+16))
    ex=specialize(ex,:(cols[slot-D]),:(cols[slot-16]))
    tail=only(x for x in ex.args if Meta.isexpr(x,:function) && x.args[1]==:(tail!(x,upper,cols,order,sparse,p)))
    tail.args[end]=specialize(tail.args[end],clean(:(if Four
        scatter4!(x,col,id,v)
    else
        Main.AdaptiveStages.scatter!(x,col,id,v)
    end)),:(scatter4!(x,col,id,v)))
    ex=specialize(ex,:(candidate!(out,x,f,cols,order,sparse,::Val{M}) where M),
                     :(solve!(out,x,f,cols,order,sparse)))
    ex=specialize(ex,clean(:(if M==6
        Main.AdaptiveStages.upper_single!(x,f.upper,view(cols,p+1:length(cols)),order,sparse)
    else
        distance=M==1 ? 0 : M==2 ? 8 : M==4 ? 32 : 16
        tail!(x,f.upper,cols,order,sparse,p,Val(distance),Val(M==5 || M==8))
    end)),:(tail!(x,f.upper,cols,order,sparse,p)))
    ex.args[end]=specialize(ex.args[end],:(M>=6 && available(f,order)),:(available(f,order)))
    ex
end
@assert fixed_kernel()==parsefile(joinpath(@__DIR__,"span16x4.jl"))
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
    Main.SingleTimed.candidate!(destination,factor.work,factor,af_columns,order,af_safe,Val(8))
    Main.SingleTimed.U_NS[]=Int(time_ns()-upper_start)
end)]
for oracle in (false,true)
    expected=deepcopy(instrumented)
    path=only(x for x in expected.args[end].args if Meta.isexpr(x,:if)).args[end].args
    path[2]=oracle ? :(Main.SingleTailIntegration.checked!(destination,factor.work,factor,af_columns,order,af_safe)) :
                     :(Main.SingleTailIntegration.solve!(destination,factor.work,factor,af_columns,order,af_safe))
    @assert clean(S.patch(deepcopy(source),oracle))==expected
    @assert occursin("single_upper_stage_only",string(S.finish_loader(H,oracle)))
end
println("Verified span16x4 specialization, measured insertion, guards and saved fallback.")
