using Test

const PREVIOUS = joinpath(@__DIR__, "../../ft-ftran-history-integrated")
if get(ENV, "FT_TEST_BASELINE", "0") == "1"
    include(joinpath(PREVIOUS, "reproduce/load.jl"))
else
    include("spike-retention.jl")
    Base.include(SpikeRetention.load_entry, Main, joinpath(PREVIOUS, "reproduce/load.jl"))
end

function handoff(A, rhs; auxiliary=true)
    f = ChainFT.Factor(A)
    direction = zeros(eltype(A), length(rhs))
    tau = similar(direction)
    ws = (factorization=f, scratch=(row_solution=direction, tau=tau, hypersparse=nothing))
    JS.forward_solve!(direction, f, rhs)
    cache = f.row_cache.prepared
    slot = only(i for i in eachindex(cache.entries) if cache.entries[i].destination === direction)
    auxiliary && JS._ordinary_forward_solve!(tau, f, rhs)
    return ws, cache, slot
end

function allocations!(ws, cache, slot, state)
    entering = cache.entries[slot]
    entering.destination = ws.scratch.row_solution
    for _ in 1:1024
        cache.next = slot
        PairFT.direct_tau!(ws, state)
    end
    return nothing
end

function main()
    @testset "Prepared pivot spike through DSE handoff" begin
        for density in (:diagonal, :dense)
            n = 8
            A = Matrix{Float64}(I, n, n)
            density === :dense && (A .+= 0.125)
            rhs = Float64.(1:n)
            ws, cache, slot = handoff(A, rhs)
            f = ws.factorization
            direction = ws.scratch.row_solution
            entry = cache.entries[slot]
            state = PairFT.State(n)
            @test cache.next == slot
            @test PairFT.direct_tau!(ws, state) === state.tau
            @test entry.destination === direction
            @test cache.next == 3-slot
            @test cache.entries[3-slot].destination === nothing
            pivot = argmax(abs.(direction))
            position, source = SpikeDirect.prepare_for_test(f, direction, pivot, 1e-12,
                                                            RowValues.acquire(f))
            @test position == f.positions[pivot]
            @test source === entry.spike
            direction[pivot] = nextfloat(direction[pivot])
            _, corrected = SpikeDirect.prepare_for_test(f, direction, pivot, 1e-12,
                                                       RowValues.acquire(f))
            @test corrected === f.spike
            @test_throws LinearAlgebra.ZeroPivotException SpikeDirect.prepare_for_test(
                f, direction, pivot, abs(direction[pivot]), RowValues.acquire(f))
            JS._invalidate_prepared_spikes!(f)
            @test all(e -> isnothing(e.destination), cache.entries)

            allocations!(ws, cache, slot, state)
            @test (@allocated allocations!(ws, cache, slot, state)) == 0
        end
        @testset "Signed zero, other slot and aliased output" begin
            A = Matrix{Float64}(I, 3, 3)
            ws, cache, slot = handoff(A, [1.0, 0.0, 2.0])
            f = ws.factorization
            d = ws.scratch.row_solution
            PairFT.direct_tau!(ws, PairFT.State(3))
            @test cache.entries[slot].destination === d
            d[2] = signbit(d[2]) ? 0.0 : -0.0
            @test last(SpikeDirect.prepare_for_test(f, d, 1, 1e-12, RowValues.acquire(f))) === f.spike
            cache.next = slot
            other = fill(9.0, 3)
            cache.entries[3-slot].destination = other
            PairFT.direct_tau!(ws, PairFT.State(3))
            @test cache.entries[slot].destination === nothing
            @test cache.entries[3-slot].destination === other
            ws2, cache2, slot2 = handoff(A, ones(3))
            alias = (factorization=ws2.factorization,
                     scratch=(row_solution=ws2.scratch.row_solution,
                              tau=ws2.scratch.row_solution, hypersparse=nothing))
            PairFT.direct_tau!(alias, PairFT.State(3))
            @test cache2.entries[slot2].destination === nothing
        end
    end
end

Base.invokelatest(main)
