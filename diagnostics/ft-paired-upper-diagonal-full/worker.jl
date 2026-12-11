module PairedUpperLive

const ARM = ENV["FT_PAIRED_UPPER_ARM"]
const PHYSICAL = ARM == "physical"
@assert ARM in ("reference", "physical")
const LIMIT = parse(Int,ENV["FT_PAIRED_UPPER_LIMIT"])
const ACTIVE = Ref(false)
const ELAPSED_NS = Ref(UInt64(0))
const CALLS = Ref(0)
const COLUMNS = Ref(0)
const FIXTURES = Ref(0)
const ROOT = pwd()

@inline function timed_upper!(mode, data, upper, columns, order, sx, sy)
    started = time_ns()
    if PHYSICAL
        Main.DiagonalScreen.physical!(mode,data,upper,columns,order,sx,sy)
    else
        Main.PackedPair.upper!(mode,data,upper,columns,order,sx,sy)
    end
    if ACTIVE[]
        ELAPSED_NS[] += time_ns()-started
        CALLS[] += 1
        COLUMNS[] += length(columns)
    end
    return nothing
end

function install!()
    Base.include(Main, joinpath(ROOT,"diagnostics/ft-paired-upper-diagonal-screen/upper.jl"))
    FIXTURES[] = Base.invokelatest(() -> Main.DiagonalScreen.fixture!())
    @assert FIXTURES[] == 12
    path = joinpath(ROOT,"diagnostics/ft-ftran-history-integrated/reproduce/paired.jl")
    mod = only(x for x in Meta.parseall(read(path,String)).args if Meta.isexpr(x,:module))
    kernel = only(x for x in mod.args[end].args if Meta.isexpr(x,:function) &&
        x.args[1] == :(kernel!(mode,out,s,f,a,b,scratch)))
    update = Main.SparseElimination.replace_checked(kernel,
        :(upper!(mode,upper_data,f.upper,columns,order,sx,sy)),
        :(Main.PairedUpperLive.timed_upper!(mode,upper_data,f.upper,columns,order,sx,sy)))
    Core.eval(Main.PackedPair,update)
    return nothing
end

report() = Dict("arm"=>ARM, "calls"=>CALLS[], "columns"=>COLUMNS[],
                "elapsed_ns"=>Int(ELAPSED_NS[]), "fixtures"=>FIXTURES[])

function worker(ex)
    if Meta.isexpr(ex,:function) && ex.args[1] == :(main())
        if LIMIT > 0
            edit=Main.SparseElimination.replace_checked
            ex=edit(ex,:(options(typemax(Int))),:(options(Main.PairedUpperLive.LIMIT)),3)
            ex=edit(ex,:(r.status == JS.OPTIMAL && d["original_primal_feasible"]),
                :(r.status == JS.ITERATION_LIMIT && r.statistics.iterations == Main.PairedUpperLive.LIMIT))
            ex=edit(ex,:(cert[2] > 0 && cert[3] == 1 && ModeFailures[] == 0 &&
                         FactoryCounts[1] > 0 && !isnothing(LastType[])),
                :(ModeFailures[] == 0 && FactoryCounts[1] > 0 && !isnothing(LastType[])))
        end
        body=ex.args[end].args
        i=only(findall(==(:(fill!(FactoryCounts, 0))),body))
        insert!(body,i,:(Main.PairedUpperLive.ACTIVE[]=true))
        i=findlast(==(:(persist(OUTPUT, d))),body)
        insert!(body,i,:(d["paired_upper_live"]=Main.PairedUpperLive.report()))
    elseif Meta.isexpr(ex,:try) && occursin("invokelatest(main)",string(ex.args[1]))
        body=ex.args[1].args
        i=only(findall(==(:(Main.UpperRefreshBuffer.install_refactor!())),body))
        insert!(body,i+1,:(Main.PairedUpperLive.install!()))
    end
    return ex
end

function mapper(ex)
    Meta.isexpr(ex,:module) && ex.args[2]===:UpperRefreshBuffer || return ex
    method=only(x for x in ex.args[end].args if Meta.isexpr(x,:function) && x.args[1]==:(worker(ex)))
    # Run after the buffer mapper on the startup block so its install call is present.
    body=method.args[end].args
    @assert last(body)==:(return ex)
    body[end]=:(return Main.PairedUpperLive.worker(ex))
    return ex
end
end

suite=joinpath(pwd(),"diagnostics/ft-upper-refresh-buffer-integrated/reproduce")
Base.include(PairedUpperLive.mapper,Main,joinpath(suite,"upper-buffer.jl"))
Base.include(UpperRefreshBuffer.entry,Main,joinpath(UpperRefreshBuffer.PREVIOUS,"medium-worker.jl"))
