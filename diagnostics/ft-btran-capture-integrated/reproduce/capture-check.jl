include("load.jl")
include("select-proof.jl")
include("install-layout.jl")
include("restore.jl")
using Test

bits(v) = reinterpret(UInt64, v)
capture_header(f) = (f.joint.slot, f.joint.age, f.joint.valid)

function original!(destination, f, rhs)
    SparseRoute.ENABLED[] = false
    try
        JS._sr_saved_transpose!(destination, f, rhs)
    finally
        SparseRoute.ENABLED[] = true
    end
end

function reset_compiled_history!(f)
    cache = f.row_cache
    cache.update_count = 0
    cache.permuted = false
    empty!(cache.operations)
    for i in eachindex(cache.order)
        cache.order[i] = i
    end
end

function compare(d; alias=false, disable=false, fresh_history=false)
    f, original = restore(d), restore(d)
    if fresh_history
        reset_compiled_history!(f)
        reset_compiled_history!(original)
    end
    if disable
        f.joint.enabled = original.joint.enabled = false
    end
    x = JS._unit_transpose_rhs(f, d.unit, d.unit_row)
    y = JS._unit_transpose_rhs(original, d.unit, d.unit_row)
    destination = alias ? f.spike : similar(d.unit)
    expected = alias ? original.spike : similar(d.unit)
    calls = CapturePermutation.COUNTS[1]
    @test JS.transpose_solve!(destination, f, x) === destination
    @test original!(expected, original, y) === expected
    @test bits(destination) == bits(expected) == bits(d.oracle_unit)
    @test bits(f.joint.row) == bits(original.joint.row)
    @test bits(f.work) == bits(original.work)
    @test bits(f.spike) == bits(original.spike)
    @test bits(f.base.work) == bits(original.base.work)
    @test capture_header(f) == capture_header(original)
    @test f.row_cache.order == original.row_cache.order == d.compiled_order
    @test isequal(f.row_cache.operations, original.row_cache.operations)
    @test CapturePermutation.COUNTS[1] - calls == Int(!disable)
end

function main()
    output, export_file = ARGS
    entries = TOML.parsefile(export_file)["states"]
    @assert length(entries) == 14 && CapturePermutation.AUDIT
    CapturePermutation.reset!()
    @testset "integrated capture and permutation" begin
        for entry in entries
            p = entry["canonical"]
            @test bytes2hex(open(sha256, p)) == entry["sha"]
            compare(deserialize(p))
        end
        d = deserialize(last(entries)["canonical"])
        compare(d; alias=true, fresh_history=true)
        compare(d; disable=true)
    end
    persist(output, Dict("passed"=>true, "states"=>length(entries),
                         "capture_permutation"=>CapturePermutation.report()))
end
Base.invokelatest(main)
