# Verify the same installed methods with the existing medium trajectory observer.
include("sparse-elimination.jl")

function medium_entry(ex)
    Meta.isexpr(ex, :module) && ex.args[2] === :MediumSpikeReference || return ex
    mapper = only(x for x in ex.args[end].args if Meta.isexpr(x, :function) &&
                  x.args[1] == :(monitor_worker(ex)))
    branch = only(x for x in mapper.args[2].args if Meta.isexpr(x, :if)).args[2].args
    i = only(findall(x -> Meta.isexpr(x, :(=)) && x.args[1] == :(nested.args[2]), branch))
    branch[i] = :(nested.args[2] = :(x -> Main.SparseElimination.worker_entry(
                         Main.MediumSpikeReference.worker($mapper(x)))))
    return ex
end

Base.include(medium_entry, Main, joinpath(@__DIR__, "../../ft-medium-spike-reference/worker.jl"))
