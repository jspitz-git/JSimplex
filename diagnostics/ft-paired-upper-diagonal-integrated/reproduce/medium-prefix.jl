module PairedUpperPrefix
const LIMIT = 2400

function limit(ex)
    Meta.isexpr(ex, :function) && ex.args[1] == :(main()) || return ex
    edit = Main.SparseElimination.replace_checked
    ex = edit(ex, :(options(typemax(Int))), :(options(Main.PairedUpperPrefix.LIMIT)), 3)
    ex = edit(ex, :(r.status == JS.OPTIMAL && d["original_primal_feasible"]),
        :(r.status == JS.ITERATION_LIMIT && r.statistics.iterations == Main.PairedUpperPrefix.LIMIT))
    return edit(ex, :(cert[2] > 0 && cert[3] == 1 && ModeFailures[] == 0 &&
                       FactoryCounts[1] > 0 && !isnothing(LastType[])),
        :(ModeFailures[] == 0 && FactoryCounts[1] > 0 && !isnothing(LastType[])))
end

function mapper(ex)
    Meta.isexpr(ex, :module) && ex.args[2] === :PairedUpperDiagonal || return ex
    method = only(x for x in ex.args[end].args if Meta.isexpr(x, :function) && x.args[1] == :(worker(ex)))
    pushfirst!(method.args[end].args, :(ex = Main.PairedUpperPrefix.limit(ex)))
    return ex
end
end

Base.include(PairedUpperPrefix.mapper, Main, joinpath(@__DIR__, "paired-upper-diagonal.jl"))
Base.include(PairedUpperDiagonal.entry, Main, joinpath(PairedUpperDiagonal.PREVIOUS, "medium-worker.jl"))
