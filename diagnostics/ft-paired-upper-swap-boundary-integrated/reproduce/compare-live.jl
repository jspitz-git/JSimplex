const DIAGNOSTICS = joinpath(pwd(), "diagnostics")
const PREVIOUS = joinpath(DIAGNOSTICS, "ft-paired-upper-rotation-boundary-integrated", "reproduce")
const MEASURED = joinpath(DIAGNOSTICS, "ft-paired-upper-swap-boundary-full")

function module_definition(path)
    return only(x for x in Meta.parseall(read(path, String)).args if Meta.isexpr(x, :module))
end

function shifted_index(ex)
    return only(findall(ex.args[end].args) do x
        Meta.isexpr(x, :macrocall) && Meta.isexpr(x.args[end], :function) &&
            x.args[end].args[1] == :(shifted(f,first))
    end)
end

without_lines(x) = x
without_lines(x::Expr) = Expr(x.head, map(without_lines, filter(a -> !(a isa LineNumberNode), x.args))...)

module SparseElimination end
sparse = joinpath(DIAGNOSTICS, "ft-sparse-elimination-integrated", "reproduce", "sparse-elimination.jl")
for name in (:replace_site, :replace_checked)
    definition = only(x for x in module_definition(sparse).args[end].args if
        Meta.isexpr(x, :function) && Meta.isexpr(x.args[1], :call) && x.args[1].args[1] === name)
    Core.eval(SparseElimination, definition)
end

ENV["FT_SWAP_FULL_LIMIT"] = "0"
Core.eval(Main, module_definition(joinpath(MEASURED, "worker.jl")))
loader = joinpath(@__DIR__, "swap-boundary-loader.jl")
include(loader)
original = module_definition(joinpath(PREVIOUS, "fusion.jl"))
integrated = SwapBoundaryIntegration.map_fusion(deepcopy(original))
index = shifted_index(original)
body = integrated.args[end].args
for arm in ("candidate", "reference")
    ENV["FT_SWAP_FULL_ARM"] = arm
    measured = SwapBoundaryFullWorker.map_fusion(deepcopy(original))
    expected = arm == "candidate" ? body[index] : original.args[end].args[index]
    @assert without_lines(measured.args[end].args[index]) == without_lines(expected) arm
end
@assert without_lines(body[index]) != without_lines(original.args[end].args[index])
body[index] = original.args[end].args[index]
@assert without_lines(integrated) == without_lines(original)
println("The integrated boundary rule matches both measured arms and changes only shifted().")
