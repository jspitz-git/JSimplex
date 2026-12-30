include(joinpath(pwd(),"diagnostics/ft-ftran-history-integrated/snapshot/src/triangular_indices.jl"))
Base.@noinline weak(column)=WeakRef(column.order)
function probe()
    rows=UpperRowIndices([1,2],UpperRowOrder(2))
    w=weak(rows)
    @show w.value===rows.order
    GC.gc()
    @show w.value rows.order
end
probe()
