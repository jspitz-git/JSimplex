module PairedFusionIntegration

const PREVIOUS = joinpath(@__DIR__, "../../ft-paired-upper-singleton-suffix-integrated/reproduce")
const SOURCE = joinpath(@__DIR__, "fusion.jl")
const INSTALLED = Ref(false)

function install!()
    Main.DiagonalSuffixIntegration.INSTALLED[] || return nothing
    Base.include(Main, SOURCE)
    Base.invokelatest() do
        Main.PairedUpperFusion.install!()
    end
    INSTALLED[] = true
    return nothing
end

function worker(ex)
    if Meta.isexpr(ex, :function) && ex.args[1] == :(main())
        body = ex.args[end].args
        i = findlast(==(:(persist(OUTPUT, d))), body)
        insert!(body, i, :(d["paired_upper_output_fusion"] = Main.PairedFusionIntegration.INSTALLED[]))
    elseif Meta.isexpr(ex, :try) && occursin("invokelatest(main)", string(ex.args[1]))
        body = ex.args[1].args
        i = only(findall(==(:(Main.DiagonalSuffixIntegration.install!())), body))
        insert!(body, i + 1, :(Main.PairedFusionIntegration.install!()))
    end
    return ex
end

function map_suffix(ex)
    Meta.isexpr(ex, :module) && ex.args[2] === :DiagonalSuffixIntegration || return ex
    method = only(x for x in ex.args[end].args if Meta.isexpr(x, :function) && x.args[1] == :(worker(ex)))
    body = method.args[end].args
    @assert last(body) == :(return ex)
    body[end] = :(return Main.PairedFusionIntegration.worker(ex))
    return ex
end

function entry(ex)
    if ex == :(include("suffix-loader.jl"))
        path = joinpath(PREVIOUS, "suffix-loader.jl")
        return :(Base.include(Main.PairedFusionIntegration.map_suffix, Main, $path))
    end
    return ex
end

end
