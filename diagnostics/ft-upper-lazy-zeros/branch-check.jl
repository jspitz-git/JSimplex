using Test

include("kernel.jl")
include("../ft-upper-init-search/init.jl")
include("../ft-upper-signs-search/signs.jl")
include("../ft-upper-signs-full/reproduce/cache.jl")
include("../ft-upper-gaps-integrated/reproduce/upper-gaps.jl")
include("../ft-ftran-history-integrated/reproduce/capture-permutation.jl")
Base.include(ex -> Meta.isexpr(ex, :module) ? ex : :(nothing), Main, joinpath(@__DIR__, "worker.jl"))

function lazy_route(ex)
    routed = DiagonalSigns.route_entry(UpperGaps.route_entry(UpperDiagonalShortcut.route_entry(ex)))
    return LazyUpperSearch.route_entry(routed)
end

function check_lazy(f, rhs, columns, order; lazy, finite=true)
    c = SparseRoute.context(f)
    history = reverse(collect(eachindex(f.work)))
    S = LazyUpperSearch
    resize!(S.CAPTURE, length(f.work))
    resize!(S.SPIKE, length(f.work))
    S.stage!(Val(:reference), f, rhs, columns, order, c, history)
    want, row, spike = copy(f.work), copy(S.CAPTURE), copy(S.SPIKE)
    reached, active = copy(c.uq), c.active
    @test all(isfinite, want) == finite
    fill!(f.work, NaN)
    @test S.stage!(Val(:lazy), f, rhs, columns, order, c, history) == lazy
    S.assert_outputs(c, row, spike, reached, active)
    lazy && LazyUpper.materialize!(f.work, c.upper, c.signs)
    @test reinterpret(UInt64, f.work) == reinterpret(UInt64, want)
    return nothing
end

function using_lazy_kernel(ex)
    if Meta.isexpr(ex, :function) && ex.args[1] == :(install())
        for e in ex.args[2].args
            e == :(Core.eval(Main, UpperSweep.variants!(UpperDiagonalShortcut.route_entry(ex)))) || continue
            e.args[end] = :(lazy_route(ex))
        end
    elseif Meta.isexpr(ex, :function) && ex.args[1] == :(test())
        ex.args[2] = quote
            @testset "Actual sparse U transpose and original fallback on poisoned scratch" begin
                check_lazy(fixture()...; lazy=true)
                check_lazy(fixture(dense=true)...; lazy=false)
                check_lazy(fixture(seed=1590)...; lazy=false)
                check_lazy(fixture(safe=false)...; lazy=false)
                check_lazy(fixture(overflow=true)...; lazy=false, finite=false)
                f, rhs, columns, order = fixture()
                check_lazy(f, rhs, copy(columns), order; lazy=false)
            end
        end
    end
    return ex
end

Base.include(using_lazy_kernel, Main, joinpath(@__DIR__, "../ft-upper-sweep-search/branch-check.jl"))
