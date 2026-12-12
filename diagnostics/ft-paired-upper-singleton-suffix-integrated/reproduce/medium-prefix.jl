include("suffix-loader.jl")

module DiagonalSuffixPrefix
const LIMIT = 2400
const CHECKS = Ref(0)
const ORACLE = Float64[]

function verify_suffix!(c, f, columns, order)
    K = Main.PairedSingletonCache
    K.rebuild!(ORACLE, f.upper, columns, order)
    @assert reinterpret(UInt64, ORACLE) == reinterpret(UInt64, c.diagonal)
    CHECKS[] += 1
    return nothing
end

function install_oracle!()
    source = Main.DiagonalSuffixIntegration.CACHE_SOURCE
    mod = only(x for x in Meta.parseall(read(source, String)).args if Meta.isexpr(x, :module))
    publish = only(x for x in mod.args[end].args if Meta.isexpr(x, :function) &&
        x.args[1].args[1] === :publish_suffix!)
    verified = Main.SupportRefresh.replace_once(publish, :(c.valid = true), quote
        c.valid = true
        Main.DiagonalSuffixPrefix.verify_suffix!(c, f, columns, order)
    end)
    Base.invokelatest() do
        Core.eval(Main.DiagonalSuffixCache, verified)
    end
    return nothing
end

function worker(ex)
    if Meta.isexpr(ex, :function) && ex.args[1] == :(main())
        edit = Main.SparseElimination.replace_checked
        ex = edit(ex, :(options(typemax(Int))), :(options(Main.DiagonalSuffixPrefix.LIMIT)), 3)
        ex = edit(ex, :(r.status == JS.OPTIMAL && d["original_primal_feasible"]),
            :(r.status == JS.ITERATION_LIMIT && r.statistics.iterations == Main.DiagonalSuffixPrefix.LIMIT))
        ex = edit(ex, :(cert[2] > 0 && cert[3] == 1 && ModeFailures[] == 0 &&
                       FactoryCounts[1] > 0 && !isnothing(LastType[])),
            :(ModeFailures[] == 0 && FactoryCounts[1] > 0 && !isnothing(LastType[])))
        body = ex.args[end].args
        start = only(findall(==(:(fill!(FactoryCounts, 0))), body))
        insert!(body, start, :(Main.DiagonalSuffixPrefix.CHECKS[] = 0))
        finish = findlast(==(:(persist(OUTPUT, d))), body)
        insert!(body, finish, :(d["suffix_oracle_checks"] = Main.DiagonalSuffixPrefix.CHECKS[]))
    elseif Meta.isexpr(ex, :try) && occursin("invokelatest(main)", string(ex.args[1]))
        body = ex.args[1].args
        i = only(findall(==(:(Main.DiagonalSuffixIntegration.install!())), body))
        insert!(body, i + 1, :(Main.DiagonalSuffixPrefix.install_oracle!()))
    end
    return ex
end

function mapper(ex)
    Meta.isexpr(ex, :module) && ex.args[2] === :PairedSingletonIntegration || return ex
    method = only(x for x in ex.args[end].args if Meta.isexpr(x, :function) && x.args[1] == :(worker(ex)))
    ex = Main.DiagonalSuffixIntegration.map_cache(ex)
    body = method.args[end].args
    @assert last(body) == :(return Main.DiagonalSuffixIntegration.worker(ex))
    body[end] = :(return Main.DiagonalSuffixPrefix.worker(Main.DiagonalSuffixIntegration.worker(ex)))
    return ex
end
end

previous = DiagonalSuffixIntegration.PREVIOUS
Base.include(DiagonalSuffixPrefix.mapper, Main, joinpath(previous, "singleton-cache.jl"))
Base.include(PairedSingletonIntegration.entry, Main, joinpath(PairedSingletonIntegration.PREVIOUS, "medium-worker.jl"))
