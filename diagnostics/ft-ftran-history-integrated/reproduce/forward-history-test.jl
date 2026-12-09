using Random
include("grouped-history-test.jl")

pack(a,b) = (VecElement(a),VecElement(b))
firstlane(v) = v[1].value
secondlane(v) = v[2].value

@testset "Forward history order and exceptional values" begin
    rng = MersenneTwister(1946)
    values = [0.0, -0.0, 1.0, -1.0, nextfloat(0.0), -nextfloat(0.0),
              floatmin(Float64), floatmax(Float64), Inf, -Inf, NaN]
    for count in (0, 1, 12, 70), _ in 1:32
        a, b = rand(rng, values, 12), rand(rng, values, 12)
        input = TestCache([(rand(rng,1:3), rand(rng,1:12), rand(rng,values)) for _ in 1:count])
        prefix = TestCache(input.operations[1:count÷2])
        GroupedHistory.prepare!(prefix)
        append!(prefix.operations, input.operations[count÷2+1:end])
        @test GroupedHistory.prepare!(prefix) == extend!(GroupIndex(), input.operations)
        expected_a, expected_b = copy(a), copy(b)
        for (target, source, coefficient) in input.operations
            expected_a[target] += coefficient * expected_a[source]
            expected_b[target] += coefficient * expected_b[source]
        end
        @test isequal(expected_a, GroupedHistory.replay_forward!(copy(a), input))
        output = GroupedHistory.replay_pair!(pack.(a,b), input, pack, firstlane, secondlane)
        @test isequal(expected_a, firstlane.(output)) && isequal(expected_b, secondlane.(output))
    end
end
