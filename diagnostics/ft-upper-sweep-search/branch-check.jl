using Test, JSimplex
const JS = JSimplex

include("sweep.jl")
include("../ft-sparse-elimination-integrated/reproduce/sparse-elimination.jl")
include("../ft-upper-diagonal-integrated/reproduce/upper-diagonal.jl")
const source = joinpath(@__DIR__, "../ft-ftran-history-integrated")
Base.include(ex -> ex == :(ChainFT.install_source_methods!()) ? :(nothing) : ex, Main,
             joinpath(source, "kernel", "chain.jl"))

# Load the exact canonical route and its native fallback in a small fixture.
function install()
    file = joinpath(source, "reproduce", "route.jl")
    ex = only(e for e in Meta.parseall(read(file, String)).args if Meta.isexpr(e, :module))
    Core.eval(Main, UpperSweep.variants!(UpperDiagonalShortcut.route_entry(ex)))
    file = joinpath(dirname(pathof(JS)), "triangular_rows.jl")
    definitions = Meta.parseall(read(file, String)).args
    ex = only(e for e in definitions if Meta.isexpr(e, :function) &&
        occursin("_transpose_upper_for_rhs!(factor::BartelsGolubFactorization", string(e.args[1])))
    call = ex.args[1].args[1]
    call.args[1] = :_sr_saved_unit_upper!
    call.args[2].args[end] = :(Main.ChainFT.Factor{T})
    Core.eval(JS, ex)
    index = only(e for e in definitions if Meta.isexpr(e, :function) &&
                 ChainFT.signature(e).args[1] === :_dense_upper_columns)
    index.args[1] = ChainFT.replace_types(index.args[1])
    Core.eval(JS, index)
end
install()

function fixture(; seed=81, dense=false, overflow=false, safe=true)
    n = 1600
    order = JS.UpperRowOrder(n)
    JS._rotate_upper_order!(order, 25, n)
    q = collect(n:-1:1)
    upper = [JS.PackedUpperColumn{Float64}(JS.UpperRowIndices([order.order[j]], order),
                [iseven(j) ? -3.0 : 2.0]) for j in 1:n]
    # The seed and several later columns can be absent from active_upper.
    upper[seed].values[1] = overflow ? nextfloat(0.0) : 1.0
    upper[112].values[1] = 1.0
    upper[1205].values[1] = 1.0
    for j in (dense ? (300:700) : (115, 1233))
        seed < j || continue
        insert!(upper[j].indices.ids, 1, order.order[seed])
        insert!(upper[j].values, 1, -0.75)
    end
    # Reading an earlier negative-zero can affect the sign of a reached
    # value. Explicit stored zero off-diagonals also stay in the sweep.
    insert!(upper[115].indices.ids, 1, order.order[2])
    insert!(upper[115].values, 1, -0.0)
    cache = JS.TriangularRowCache(Float64, n)
    f = ChainFT.from_parts(nothing, upper, q, copy(q), JS.ForrestTomlinUpdate{Float64}[],
            zeros(n), zeros(n), Vector{Int}[], JS.ForrestTomlinUpdate{Float64}[],
            0, nothing, cache)
    columns = JS._dense_upper_columns(f)
    cache.upper_prefix_safe &= safe
    return f, JS._unit_transpose_rhs(f, zeros(n), q[seed]), columns, order
end

function check_branch(methods, f, rhs, columns, order; sparse, finite=true, contains_identity=false)
    state = SparseRoute.context(f)
    reference = first(methods)
    UpperSweep.trial!(reference, f, rhs, columns, order, 1)
    expected = copy(f.work)
    selected = state.active ? copy(state.uq) : nothing
    @test state.active == sparse
    @test all(isfinite, expected) == finite
    if contains_identity
        @test any(id -> !insorted(order.positions[id], columns), selected)
    end
    for method in methods
        UpperSweep.trial!(method, f, rhs, columns, order, 2)
        @test reinterpret(UInt64, f.work) == reinterpret(UInt64, expected)
        @test state.active == sparse
    end
end

function test()
    methods = (SparseRoute.upper_reference!, SparseRoute.upper_trusted!,
               SparseRoute.upper_prefix!, SparseRoute.upper_gaps!)
    @testset "Signed zeros, rotation, inactive identity, and original fallbacks" begin
        check_branch(methods, fixture()...; sparse=true, contains_identity=true)
        check_branch(methods, fixture(dense=true)...; sparse=false)
        check_branch(methods, fixture(seed=1590)...; sparse=false)
        check_branch(methods, fixture(safe=false)...; sparse=false)
        check_branch(methods, fixture(overflow=true)...; sparse=false, finite=false)
    end
end
Base.invokelatest(test)
