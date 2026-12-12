module DiagonalSuffixIntegration

const PREVIOUS = joinpath(@__DIR__, "../../ft-paired-upper-singleton-cache-integrated/reproduce")
const CACHE_SOURCE = joinpath(@__DIR__, "suffix-cache.jl")
const INSTALLED = Ref(false)

function install!()
    Main.PairedSingletonIntegration.INSTALLED[] || return nothing
    Base.include(Main, CACHE_SOURCE)
    support = joinpath(@__DIR__, "../../ft-upper-support-integrated/reproduce/support-refresh.jl")
    Base.invokelatest() do
        Main.DiagonalSuffixCache.install!(support)
    end
    INSTALLED[] = true
    return nothing
end

function worker(ex)
    if Meta.isexpr(ex, :function) && ex.args[1] == :(main())
        body = ex.args[end].args
        i = findlast(==(:(persist(OUTPUT, d))), body)
        insert!(body, i, :(d["paired_upper_singleton_suffix"] = Main.DiagonalSuffixIntegration.INSTALLED[]))
    elseif Meta.isexpr(ex, :try) && occursin("invokelatest(main)", string(ex.args[1]))
        body = ex.args[1].args
        i = only(findall(==(:(Main.PairedSingletonIntegration.install!())), body))
        insert!(body, i + 1, :(Main.DiagonalSuffixIntegration.install!()))
    end
    return ex
end

function map_cache(ex)
    Meta.isexpr(ex, :module) && ex.args[2] === :PairedSingletonIntegration || return ex
    method = only(x for x in ex.args[end].args if Meta.isexpr(x, :function) && x.args[1] == :(worker(ex)))
    body = method.args[end].args
    @assert last(body) == :(return ex)
    body[end] = :(return Main.DiagonalSuffixIntegration.worker(ex))
    return ex
end

function entry(ex)
    if ex == :(include("singleton-cache.jl"))
        path = joinpath(PREVIOUS, "singleton-cache.jl")
        return :(Base.include(Main.DiagonalSuffixIntegration.map_cache, Main, $path))
    end
    return ex
end

end
