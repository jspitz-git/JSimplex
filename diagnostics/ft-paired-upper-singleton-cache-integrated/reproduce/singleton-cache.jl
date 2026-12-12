module PairedSingletonIntegration

const PREVIOUS = joinpath(@__DIR__, "../../ft-paired-upper-diagonal-integrated/reproduce")
const INSTALLED = Ref(false)

function support_definition(path)
    mod=only(ex for ex in Meta.parseall(read(path,String)).args if Meta.isexpr(ex,:module))
    ex=only(x for x in mod.args[end].args if Meta.isexpr(x,:function) && x.args[1] == :(refresh!(f,c)))
    return Main.SupportRefresh.replace_once(ex,:(rows.upper_dirty_from = last + 1), quote
        rows.upper_dirty_from=last+1
        Main.PairedSingletonCache.publish!(f,first,last)
    end)
end

function kernel_definition(path)
    kernel=Main.PairedUpperDiagonal.kernel_definition(path)
    body=only(ex for ex in kernel.args[end].args if Meta.isexpr(ex,:if) &&
        ex.args[1]==:(isnothing(order))).args[end].args
    old=:(Main.PairedUpperKernel.physical!(mode,upper_data,f.upper,columns,order,sx,sy))
    i=only(findall(==(old),body))
    body[i]=:(Main.PairedSingletonCache.upper!(mode,upper_data,f,columns,order,sx,sy))
    return kernel
end

function dense_definition()
    return :(function _dense_upper_columns(f::Main.ChainFT.Factor{Float64})
        cache=f.row_cache
        return cache.upper_dirty ? Main.PairedSingletonCache.dirty!(f) : cache.active_upper
    end)
end

function install!()
    Main.PairedUpperDiagonal.INSTALLED[] || return nothing
    Base.include(Main, joinpath(@__DIR__, "cache.jl"))
    diagnostics=joinpath(@__DIR__,"../..")
    support=joinpath(diagnostics,"ft-upper-support-integrated/reproduce/support-refresh.jl")
    paired=joinpath(diagnostics,"ft-ftran-history-integrated/reproduce/paired.jl")
    Core.eval(Main.SupportRefresh,support_definition(support))
    Core.eval(Main.JS,dense_definition())
    Core.eval(Main.PackedPair,kernel_definition(paired))
    INSTALLED[]=true
    return nothing
end

function worker(ex)
    if Meta.isexpr(ex,:function) && ex.args[1]==:(main())
        body=ex.args[end].args
        i=only(findall(==(:(fill!(FactoryCounts, 0))),body))
        insert!(body,i,:(Main.PairedSingletonIntegration.INSTALLED[] && Main.PairedSingletonCache.reset!()))
        i=findlast(==(:(persist(OUTPUT, d))),body)
        insert!(body,i,quote
            d["paired_upper_singleton_cache"] = Main.PairedSingletonIntegration.INSTALLED[]
            if d["paired_upper_singleton_cache"]
                d["paired_upper_singleton_cache_elements"] = length(Main.PairedSingletonCache.CACHE.diagonal)
            end
        end)
    elseif Meta.isexpr(ex,:try) && occursin("invokelatest(main)",string(ex.args[1]))
        body=ex.args[1].args
        i=only(findall(==(:(Main.PairedUpperDiagonal.install!())),body))
        insert!(body,i+1,:(Main.PairedSingletonIntegration.install!()))
    end
    return ex
end

function map_diagonal(ex)
    Meta.isexpr(ex,:module) && ex.args[2]===:PairedUpperDiagonal || return ex
    method=only(x for x in ex.args[end].args if Meta.isexpr(x,:function) && x.args[1]==:(worker(ex)))
    body=method.args[end].args
    @assert last(body)==:(return ex)
    body[end]=:(return Main.PairedSingletonIntegration.worker(ex))
    return ex
end

function entry(ex)
    if ex==:(include("paired-upper-diagonal.jl"))
        path=joinpath(PREVIOUS,"paired-upper-diagonal.jl")
        return :(Base.include(Main.PairedSingletonIntegration.map_diagonal,Main,$path))
    end
    return ex
end
end
