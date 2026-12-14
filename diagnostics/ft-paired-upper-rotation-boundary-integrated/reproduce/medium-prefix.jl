include("fusion-loader.jl")

module PairedFusionPrefix

const LIMIT = 2400
const ACTIVE = Ref(false)
const FUSED = Ref(0)
const CHECKS = Ref(0)
const DIAGONAL = Float64[]

function expected!(mode,data,f,columns,order,sx,sy,prefix)
    ACTIVE[] || return nothing
    call = (FUSED[] += 1)
    (call-1) % 97 == 0 || return nothing
    K = Main.PairedSingletonCache
    @assert columns == 1:length(data)
    K.rebuild!(DIAGONAL,f.upper,columns,order)
    @assert reinterpret(UInt64,DIAGONAL) == reinterpret(UInt64,K.CACHE.diagonal)
    @assert all(j -> !iszero(DIAGONAL[order.order[j]]),1:prefix)
    expected = copy(data)
    K.cached!(mode,expected,f.upper,columns,order,sx,sy,DIAGONAL)
    return expected
end

function verify!(expected,out,s,f,order)
    expected === nothing && return nothing
    P = Main.PackedPair
    for j in eachindex(f.column_order)
        dest = f.column_order[j]
        physical = order.order[j]
        x = reinterpret(UInt64,P.firstlane(expected[physical]))
        y = reinterpret(UInt64,P.secondlane(expected[physical]))
        @assert reinterpret(UInt64,out[dest]) == reinterpret(UInt64,f.work[physical]) == x
        @assert reinterpret(UInt64,s.tau[dest]) == reinterpret(UInt64,s.work[physical]) == y
    end
    CHECKS[] += 1
    return nothing
end

function install_oracle!()
    Base.invokelatest() do
        fusion = Main.PairedUpperFusion
        finish = fusion.method(Main.PairedFusionIntegration.SOURCE,:finish!)
        branch = only(x for x in finish.args[end].args if Meta.isexpr(x,:if) && x.args[1] == :(prefix > 0))
        body = branch.args[2].args
        pushfirst!(body,:(expected = Main.PairedFusionPrefix.expected!(mode,data,f,columns,order,sx,sy,prefix)))
        push!(body,:(Main.PairedFusionPrefix.verify!(expected,out,s,f,order)))
        Core.eval(fusion,finish)
    end
    return nothing
end

function worker(ex)
    if Meta.isexpr(ex,:function) && ex.args[1] == :(main())
        edit = Main.SparseElimination.replace_checked
        ex = edit(ex,:(options(typemax(Int))),:(options(Main.PairedFusionPrefix.LIMIT)),3)
        ex = edit(ex,:(r.status == JS.OPTIMAL && d["original_primal_feasible"]),
            :(r.status == JS.ITERATION_LIMIT && r.statistics.iterations == Main.PairedFusionPrefix.LIMIT))
        ex = edit(ex,:(cert[2] > 0 && cert[3] == 1 && ModeFailures[] == 0 &&
                       FactoryCounts[1] > 0 && !isnothing(LastType[])),
            :(ModeFailures[] == 0 && FactoryCounts[1] > 0 && !isnothing(LastType[])))
        body = ex.args[end].args
        start = only(findall(==(:(fill!(FactoryCounts, 0))),body))
        insert!(body,start,:(Main.PairedFusionPrefix.ACTIVE[]=true))
        stop = findlast(==(:(persist(OUTPUT, d))),body)
        insert!(body,stop,quote
            d["fusion_calls"] = Main.PairedFusionPrefix.FUSED[]
            d["fusion_oracle_checks"] = Main.PairedFusionPrefix.CHECKS[]
        end)
    elseif Meta.isexpr(ex,:try) && occursin("invokelatest(main)",string(ex.args[1]))
        body = ex.args[1].args
        i = only(findall(==(:(Main.PairedFusionIntegration.install!())),body))
        insert!(body,i+1,:(Main.PairedFusionPrefix.install_oracle!()))
    end
    return ex
end

function mapper(ex)
    Meta.isexpr(ex,:module) && ex.args[2] === :DiagonalSuffixIntegration || return ex
    method = only(x for x in ex.args[end].args if Meta.isexpr(x,:function) && x.args[1] == :(worker(ex)))
    ex = Main.PairedFusionIntegration.map_suffix(ex)
    body = method.args[end].args
    @assert last(body) == :(return Main.PairedFusionIntegration.worker(ex))
    body[end] = :(return Main.PairedFusionPrefix.worker(Main.PairedFusionIntegration.worker(ex)))
    return ex
end

end

previous = PairedFusionIntegration.PREVIOUS
Base.include(PairedFusionPrefix.mapper,Main,joinpath(previous,"suffix-loader.jl"))
Base.include(DiagonalSuffixIntegration.entry,Main,joinpath(DiagonalSuffixIntegration.PREVIOUS,"medium-worker.jl"))
