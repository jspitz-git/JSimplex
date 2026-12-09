using SHA, Serialization, SparseArrays, TOML
include("fused.jl")

const REPS = 256
const EXPORT, DEST, ORDER = ARGS
@assert ORDER in ("RC", "CR") && !isfile(DEST)

function separate!(row, spike, work, upper, history)
    for i in eachindex(row)
        row[i] = work[upper[i]]
    end
    for i in eachindex(history)
        physical = upper[i]
        target = history[i]
        spike[target] = work[physical]
    end
    nothing
end

function batch!(copy!::F, row, spike, work, upper, history) where F
    for _ in 1:REPS
        copy!(row, spike, work, upper, history)
    end
    nothing
end

function main()
    states = TOML.parsefile(EXPORT)["states"]
    routes = (("reference", separate!), ("candidate", FusedCapture.copy_both!))
    cases = Dict{String,Any}[]
    for state in (ORDER == "RC" ? states : reverse(states))
        path = state["canonical"]
        @assert bytes2hex(open(sha256, path)) == state["sha"]
        d = deserialize(path)
        upper, history = d.upper_order, d.compiled_order
        for (kind, work) in (("stored", d.oracle_unit), ("dense", sin.(1.0:length(upper))))
            row, spike = similar(work), similar(work)
            expected = work[upper]
            record = Dict{String,Any}("state" => state["state"], "sha" => state["sha"], "kind" => kind,
                                     "nonzeros" => count(!iszero, work), "n" => length(work))
            for (role, copy!) in (ORDER == "RC" ? routes : reverse(routes))
                batch!(copy!, row, spike, work, upper, history)
                t = @timed batch!(copy!, row, spike, work, upper, history)
                @assert reinterpret(UInt64, row) == reinterpret(UInt64, expected)
                @assert reinterpret(UInt64, spike[history]) == reinterpret(UInt64, expected)
                record[role] = Dict("seconds" => t.time, "compilation" => t.compile_time,
                                    "allocations" => Base.gc_alloc_count(t.gcstats), "bytes" => t.bytes)
            end
            push!(cases, record)
        end
    end
    open(DEST, "w") do io
        TOML.print(io, Dict("order" => ORDER, "repeats" => REPS, "cases" => cases,
                            "export_sha256" => bytes2hex(open(sha256, EXPORT))))
    end
end
main()
