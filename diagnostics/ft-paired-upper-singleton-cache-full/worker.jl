module SingletonUpperFull

const ARM=ENV["FT_PAIRED_UPPER_ARM"]
const CACHED=ARM=="cached"
@assert ARM in ("reference","cached")
const LIMIT=parse(Int,ENV["FT_PAIRED_UPPER_LIMIT"])
const ACTIVE=Ref(false)
const CALLS=Ref(0)
const COLUMNS=Ref(0)
const HITS=Ref(0)
const UPPER_NS=Ref(UInt64(0))
const SCREEN=joinpath(pwd(),"diagnostics/ft-paired-upper-singleton-cache-screen")

@inline function upper!(mode,data,f,columns,order,sx,sy)
    ready=false
    if CACHED
        start=time_ns()
        ready=Main.SingletonUpperProbe.prepare!(f,columns,order,data)
        Main.SingletonUpperProbe.PREP_NS[]+=time_ns()-start
    end
    start=time_ns()
    if ready
        Main.SingletonUpperProbe.cached!(mode,data,f.upper,columns,order,sx,sy,
            Main.SingletonUpperProbe.CACHE.diagonal)
    else
        Main.PairedUpperKernel.physical!(mode,data,f.upper,columns,order,sx,sy)
    end
    if ACTIVE[]
        UPPER_NS[]+=time_ns()-start
        CALLS[]+=1
        COLUMNS[]+=length(columns)
        HITS[]+=ready
    end
    return nothing
end

function reset!()
    if CACHED
        p=Main.SingletonUpperProbe
        c=p.CACHE
        c.valid=false
        c.pending=false
        c.age=-1
        c.factor=WeakRef(nothing)
        c.upper=WeakRef(nothing)
        c.order=WeakRef(nothing)
        c.diagonal=Float64[]
        p.BUILDS[]=p.SCANNED[]=p.UPDATES[]=p.TOUCHED[]=p.PEAK_BYTES[]=0
        p.PREP_NS[]=p.BUILD_NS[]=p.UPDATE_NS[]=p.DIRTY_NS[]=0
    end
    ACTIVE[]=true
    return nothing
end

function report()
    probe=Main.SingletonUpperProbe.report()
    delete!(probe,"samples")
    delete!(probe,"calls")
    delete!(probe,"cache_hits")
    return merge(probe,Dict("arm"=>ARM,"calls"=>CALLS[],"columns"=>COLUMNS[],
        "cache_hits"=>HITS[],"fallback_calls"=>CALLS[]-HITS[],"elapsed_ns"=>Int(UPPER_NS[])))
end

function install!()
    Base.include(Main,joinpath(SCREEN,"cache-probe.jl"))
    Base.invokelatest() do
        if CACHED
            Main.SingletonUpperProbe.install!()
            Main.SingletonUpperProbe.ACTIVE[]=true
        else
            Main.SingletonUpperProbe.FIXTURES[]=Main.SingletonUpperProbe.fixture!()
        end
        path=joinpath(pwd(),"diagnostics/ft-ftran-history-integrated/reproduce/paired.jl")
        baseline=Main.PairedUpperDiagonal.kernel_definition(path)
        kernel=Main.SparseElimination.replace_checked(baseline,
            :(Main.PairedUpperKernel.physical!(mode,upper_data,f.upper,columns,order,sx,sy)),
            :(Main.SingletonUpperFull.upper!(mode,upper_data,f,columns,order,sx,sy)))
        Core.eval(Main.PackedPair,kernel)
    end
    return nothing
end

function worker(ex)
    if Meta.isexpr(ex,:function) && ex.args[1]==:(main())
        if LIMIT>0
            edit=Main.SparseElimination.replace_checked
            ex=edit(ex,:(options(typemax(Int))),:(options(Main.SingletonUpperFull.LIMIT)),3)
            ex=edit(ex,:(r.status == JS.OPTIMAL && d["original_primal_feasible"]),
                :(r.status == JS.ITERATION_LIMIT && r.statistics.iterations == Main.SingletonUpperFull.LIMIT))
            ex=edit(ex,:(cert[2] > 0 && cert[3] == 1 && ModeFailures[] == 0 &&
                         FactoryCounts[1] > 0 && !isnothing(LastType[])),
                :(ModeFailures[] == 0 && FactoryCounts[1] > 0 && !isnothing(LastType[])))
        end
        body=ex.args[end].args
        i=only(findall(==(:(fill!(FactoryCounts, 0))),body))
        insert!(body,i,:(Main.SingletonUpperFull.reset!()))
        i=findlast(==(:(persist(OUTPUT, d))),body)
        insert!(body,i,:(d["paired_upper_live"]=Main.SingletonUpperFull.report()))
    elseif Meta.isexpr(ex,:try) && occursin("invokelatest(main)",string(ex.args[1]))
        body=ex.args[1].args
        i=only(findall(==(:(Main.PairedUpperDiagonal.install!())),body))
        insert!(body,i+1,:(Main.SingletonUpperFull.install!()))
    end
    return ex
end

function map_integrated(ex)
    Meta.isexpr(ex,:module) && ex.args[2]===:PairedUpperDiagonal || return ex
    method=only(x for x in ex.args[end].args if Meta.isexpr(x,:function) && x.args[1]==:(worker(ex)))
    body=method.args[end].args
    @assert last(body)==:(return ex)
    body[end]=:(return Main.SingletonUpperFull.worker(ex))
    return ex
end
end

suite=joinpath(pwd(),"diagnostics/ft-paired-upper-diagonal-integrated/reproduce")
Base.include(SingletonUpperFull.map_integrated,Main,joinpath(suite,"paired-upper-diagonal.jl"))
Base.include(PairedUpperDiagonal.entry,Main,joinpath(PairedUpperDiagonal.PREVIOUS,"medium-worker.jl"))
