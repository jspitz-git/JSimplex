module SwapBoundaryIntegration

const PREVIOUS = joinpath(@__DIR__, "../../ft-paired-upper-rotation-boundary-integrated/reproduce")

function map_fusion(ex)
    Meta.isexpr(ex, :module) && ex.args[2] === :PairedUpperFusion || return ex
    body = ex.args[end].args
    i = only(findall(body) do x
        Meta.isexpr(x, :macrocall) && Meta.isexpr(x.args[end], :function) &&
            x.args[end].args[1] == :(shifted(f,first))
    end)
    # The certified update rotates the same physical identities even when a
    # row exchanges coefficients with the spike. Publication rechecks the
    # touched columns in f.support and the final column before using the prefix.
    body[i] = Main.SparseElimination.replace_checked(body[i],
        :(update.pivot == first && isempty(update.swapped_rows)), :(update.pivot == first))
    return ex
end

function worker(ex)
    if Meta.isexpr(ex, :function) && ex.args[1] == :(main())
        body = ex.args[end].args
        i = findlast(==(:(persist(OUTPUT, d))), body)
        insert!(body, i, :(d["paired_upper_swap_boundary"] = Main.PairedFusionIntegration.INSTALLED[]))
    end
    return ex
end

function map_loader(ex)
    Meta.isexpr(ex, :module) && ex.args[2] === :PairedFusionIntegration || return ex
    body = ex.args[end].args
    install = only(x for x in body if Meta.isexpr(x, :function) && x.args[1] == :(install!()))
    statements = install.args[end].args
    i = only(findall(==(:(Base.include(Main, SOURCE))), statements))
    statements[i] = :(Base.include(Main.SwapBoundaryIntegration.map_fusion, Main, SOURCE))

    method = only(x for x in body if Meta.isexpr(x, :function) && x.args[1] == :(worker(ex)))
    statements = method.args[end].args
    @assert last(statements) == :(return ex)
    statements[end] = :(return Main.SwapBoundaryIntegration.worker(ex))
    return ex
end

function entry(ex)
    if ex == :(include("fusion-loader.jl"))
        path = joinpath(PREVIOUS, "fusion-loader.jl")
        return :(Base.include(Main.SwapBoundaryIntegration.map_loader, Main, $path))
    end
    return ex
end

end
