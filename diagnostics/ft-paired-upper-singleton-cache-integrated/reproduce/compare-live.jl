# The integration strips timing and counting but preserves the measured transforms.
include("singleton-cache.jl")

function numerical(x)
    x isa Expr || return x
    if x == :(Main.SingletonUpperProbe)
        return :(Main.PairedSingletonCache)
    end
    return Expr(x.head, map(numerical, filter(keep, x.args))...)
end

function keep(x)
    x isa LineNumberNode && return false
    x isa Expr || return true
    if x.head in (:(=), :(+=))
        lhs=x.args[1]
        lhs in (:started,:checked) && return false
        if Meta.isexpr(lhs,:ref) && lhs.args[1] in
                (:BUILD_NS,:BUILDS,:SCANNED,:PEAK_BYTES,:DIRTY_NS,:TOUCHED,:UPDATES,:UPDATE_NS)
            return false
        end
    end
    return true
end

function module_body(path,name)
    ex=only(x for x in Meta.parseall(read(path,String)).args if Meta.isexpr(x,:module) && x.args[2]===name)
    return ex.args[end].args
end

function method(body,name)
    return only(y for x in body if x isa Expr for y in (x,x.args...) if
        Meta.isexpr(y,:function) && y.args[1].args[1] === name)
end

root=pwd()
probe=module_body(joinpath(root,"diagnostics/ft-paired-upper-singleton-cache-screen/cache-probe.jl"),:SingletonUpperProbe)
cached=module_body(joinpath(@__DIR__,"cache.jl"),:PairedSingletonCache)
for name in (:singleton,:rebuild!,:owns,:prepare!,:publish!,:cached!)
    @assert numerical(method(probe,name))==numerical(method(cached,name)) name
end
a=numerical(deepcopy(method(probe,:dirty!)))
@assert length(a.args[end].args)==4
blocks=a.args[end].args
@assert blocks[1].args[1]==blocks[3].args[1]==:(ACTIVE[])
a.args[end].args=[blocks[1].args[2].args; blocks[2:2]; blocks[3].args[2].args; blocks[4:4]]
@assert a==numerical(method(cached,:dirty!))

support_path=joinpath(root,"diagnostics/ft-upper-support-integrated/reproduce/support-refresh.jl")
include(support_path)
before=numerical(method(module_body(support_path,:SupportRefresh),:refresh!))
after=numerical(PairedSingletonIntegration.support_definition(support_path))
restored=Main.SupportRefresh.replace_once(after,numerical(quote
    rows.upper_dirty_from=last+1
    Main.PairedSingletonCache.publish!(f,first,last)
end), :(rows.upper_dirty_from=last+1))
@assert before==restored
measured_support=method(probe,:support_definition).args[end].args
insertion=only(x.args[2] for x in measured_support if Meta.isexpr(x,:(=)) && x.args[1]===:inner)
@assert numerical(only(insertion.args[end].args))==numerical(quote
    rows.upper_dirty_from=last+1
    Main.PairedSingletonCache.publish!(f,first,last)
end)

diag=joinpath(root,"diagnostics/ft-paired-upper-diagonal-integrated/reproduce/paired-upper-diagonal.jl")
include(diag)
paired=joinpath(root,"diagnostics/ft-ftran-history-integrated/reproduce/paired.jl")
before=PairedUpperDiagonal.kernel_definition(paired)
after=PairedSingletonIntegration.kernel_definition(paired)
old=:(Main.PairedUpperKernel.physical!(mode,upper_data,f.upper,columns,order,sx,sy))
new=:(Main.PairedSingletonCache.upper!(mode,upper_data,f,columns,order,sx,sy))
@assert numerical(Main.SupportRefresh.replace_once(after,new,old))==numerical(before)

measured=module_body(joinpath(root,"diagnostics/ft-paired-upper-singleton-cache-full/worker.jl"),:SingletonUpperFull)
body=method(measured,:upper!).args[end].args
timed=only(x for x in body if Meta.isexpr(x,:if) && x.args[1] == :ready)
result=numerical(method(cached,:upper!)).args[end].args
@assert result[1]==:(ready=prepare!(f,columns,order,data))
replace_owner(x) = x
function replace_owner(x::Expr)
    isqualified = Meta.isexpr(x,:.) && x.args[1]==:(Main.PairedSingletonCache)
    return isqualified ? x.args[2].value : Expr(x.head,map(replace_owner,x.args)...)
end
@assert result[2]==replace_owner(numerical(timed))
@assert result[3]==:(return nothing)
install=method(probe,:install!)
declaration=only(x for x in install.args[end].args if Meta.isexpr(x,:macrocall) &&
    x.args[1]==Symbol("@eval"))
@assert numerical(declaration.args[end])==numerical(PairedSingletonIntegration.dense_definition())
println("Integrated cache and fallback use the measured numerical transforms.")
