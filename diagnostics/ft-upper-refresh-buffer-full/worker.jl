module UpperBufferPairs

const ROOT = pwd()
const SCREEN = joinpath(ROOT, "diagnostics/ft-upper-refresh-buffer-screen/worker.jl")
const SMOKE_LIMIT = parse(Int, get(ENV, "FT_UPPER_SMOKE_LIMIT", "0"))
const INDEX_NS = Ref(UInt64(0))
const INDEX_CALLS = Ref(0)
const SIGN_NS = Ref(UInt64(0))
const SIGN_CALLS = Ref(0)

function install_timers!()
    J = Main.DiagonalSigns
    # The untyped methods are the installed prototype implementations.
    # Use their signatures explicitly so both arms execute those same bodies.
    Core.eval(J, quote
        function dirty!(f::Main.ChainFT.Factor{Float64})
            Main.FirstUpperScreen.ACTIVE[] || return invoke(dirty!, Tuple{Any}, f)
            started = time_ns()
            columns = invoke(dirty!, Tuple{Any}, f)
            Main.UpperBufferPairs.INDEX_NS[] += time_ns() - started
            Main.UpperBufferPairs.INDEX_CALLS[] += 1
            return columns
        end
        function rebuild!(c, f::Main.ChainFT.Factor{Float64}, columns, order)
            Main.FirstUpperScreen.ACTIVE[] || return invoke(rebuild!, Tuple{Any,Any,Any,Any}, c, f, columns, order)
            started = time_ns()
            signs = invoke(rebuild!, Tuple{Any,Any,Any,Any}, c, f, columns, order)
            Main.UpperBufferPairs.SIGN_NS[] += time_ns() - started
            Main.UpperBufferPairs.SIGN_CALLS[] += 1
            return signs
        end
    end)
    return nothing
end

report() = Dict("index_ns"=>Int(INDEX_NS[]), "index_calls"=>INDEX_CALLS[],
                "sign_ns"=>Int(SIGN_NS[]), "sign_calls"=>SIGN_CALLS[])

function map_worker(ex)
    if Meta.isexpr(ex, :function) && ex.args[1] == :(main())
        if SMOKE_LIMIT > 0
            # Only the separate preflight may terminate at an iteration limit.
            edit = Main.SparseElimination.replace_checked
            ex = edit(ex, :(options(typemax(Int))), :(options(Main.UpperBufferPairs.SMOKE_LIMIT)), 3)
            ex = edit(ex, :(r.status == JS.OPTIMAL && d["original_primal_feasible"]),
                :(r.status == JS.ITERATION_LIMIT && r.statistics.iterations == Main.UpperBufferPairs.SMOKE_LIMIT))
            ex = edit(ex, :(cert[2] > 0 && cert[3] == 1 && ModeFailures[] == 0 &&
                         FactoryCounts[1] > 0 && !isnothing(LastType[])),
                :(ModeFailures[] == 0 && FactoryCounts[1] > 0 && !isnothing(LastType[])))
        end
        statements = ex.args[2].args
        start = only(findall(==(:(fill!(FactoryCounts, 0))), statements))
        insert!(statements, start, :(Main.FirstUpperScreen.ACTIVE[] = true))
        finish = findlast(==(:(persist(OUTPUT, d))), statements)
        insert!(statements, finish, :(d["first_upper_screen"] = Main.FirstUpperScreen.report()))
        insert!(statements, finish + 1, :(d["upper_refresh_timing"] = Main.UpperBufferPairs.report()))
    elseif Meta.isexpr(ex, :try) && occursin("invokelatest(main)", string(ex.args[1]))
        start = ex.args[1].args
        i = only(findall(==(:(Main.FreshUpper.install!())), start))
        insert!(start, i + 1, :(Main.FirstUpperScreen.install!()))
        insert!(start, i + 2, :(Main.UpperBufferPairs.install_timers!()))
    end
    return ex
end

function screen_mapper(ex)
    Meta.isexpr(ex, :module) && ex.args[2] === :FirstUpperScreen || return ex
    body = ex.args[end].args
    mapper = only(x for x in body if Meta.isexpr(x, :function) && x.args[1] == :(map_worker(ex)))
    mapper.args[2] = :(return Main.UpperBufferPairs.map_worker(ex))
    return ex
end

end

Base.include(UpperBufferPairs.screen_mapper, Main, UpperBufferPairs.SCREEN)
