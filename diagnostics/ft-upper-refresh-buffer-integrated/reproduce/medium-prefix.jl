# Exercise the integrated fast path on a finite prefix of the measured input.
module BufferMediumPrefix
const LIMIT = 2400

function limit(ex)
    Meta.isexpr(ex, :function) && ex.args[1] == :(main()) || return ex
    edit = Main.SparseElimination.replace_checked
    ex = edit(ex, :(options(typemax(Int))), :(options(Main.BufferMediumPrefix.LIMIT)), 3)
    ex = edit(ex, :(r.status == JS.OPTIMAL && d["original_primal_feasible"]),
              :(r.status == JS.ITERATION_LIMIT && r.statistics.iterations == Main.BufferMediumPrefix.LIMIT))
    return edit(ex, :(cert[2] > 0 && cert[3] == 1 && ModeFailures[] == 0 &&
                       FactoryCounts[1] > 0 && !isnothing(LastType[])),
                    :(ModeFailures[] == 0 && FactoryCounts[1] > 0 && !isnothing(LastType[])))
end

function mapper(ex)
    Meta.isexpr(ex, :module) && ex.args[2] === :UpperRefreshBuffer || return ex
    worker = only(x for x in ex.args[end].args if Meta.isexpr(x, :function) && x.args[1] == :(worker(ex)))
    pushfirst!(worker.args[2].args, :(ex = Main.BufferMediumPrefix.limit(ex)))
    return ex
end
end

suite = joinpath(pwd(), "diagnostics/ft-upper-refresh-buffer-integrated/reproduce")
Base.include(BufferMediumPrefix.mapper, Main, joinpath(suite, "upper-buffer.jl"))
Base.include(UpperRefreshBuffer.entry, Main, joinpath(UpperRefreshBuffer.PREVIOUS, "medium-worker.jl"))
