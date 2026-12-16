module TailWorker

const CURRENT = joinpath(pwd(),"diagnostics/ft-paired-upper-adaptive-spans-integrated/reproduce")
const LIMIT = parse(Int,ENV["FT_TAIL_LIMIT"])

const ARM = ENV["FT_TAIL_ARM"]
@assert ARM in ("reference","direct_unroll")
const ACTIVE = Ref(false)
const CHECKS = Ref(0)
const CALLS = Ref(0)
const FUSED = Ref(0)
const PREFIX_COLUMNS = Ref(0)
const PREP_NS = Ref(UInt64(0))
const UPPER_NS = Ref(UInt64(0))
const TAIL_NS = Ref(UInt64(0))
const PUBLICATION_NS = Ref(UInt64(0))

@inline function finish!(start,entered,prefix)
    if ACTIVE[]
        UPPER_NS[] += time_ns()-entered
        PREP_NS[] += entered-start
        CALLS[] += 1
        FUSED[] += prefix>0
        PREFIX_COLUMNS[] += prefix
    end
    return nothing
end

@inline function add!(counter,start)
    ACTIVE[] && (counter[] += time_ns()-start)
    return nothing
end

report() = Dict("arm"=>ARM,"calls"=>CALLS[],"fused_calls"=>FUSED[],"fused_columns"=>PREFIX_COLUMNS[],
    "upper_ns"=>Int(UPPER_NS[]),"prepare_ns"=>Int(PREP_NS[]),"tail_ns"=>Int(TAIL_NS[]),
    "publication_ns"=>Int(PUBLICATION_NS[]),"fixtures"=>Main.TailProbe.FIXTURES[],"checks"=>CHECKS[])

function install!()
    Base.include(Main,joinpath(@__DIR__,"candidate.jl"))
    Base.invokelatest() do
        fusion = Main.PairedUpperFusion
        source = Main.PairedFusionIntegration.SOURCE
        edit = Main.SparseElimination.replace_checked
        definition = only(x for x in Meta.parseall(read(source,String)).args if Meta.isexpr(x,:module))
        body = Main.AdaptiveSpanIntegration.map_fusion(definition).args[end].args
        method(name) = only(x for x in body if Meta.isexpr(x,:function) && x.args[1].args[1] === name)
        shifted = only(x for x in body if Meta.isexpr(x,:macrocall) &&
            Meta.isexpr(x.args[end],:function) && x.args[end].args[1] == :(shifted(f,first)))
        Core.eval(fusion,edit(shifted,:(Main.SpanController.publish!(f,first)),quote
            publication_start = time_ns()
            Main.SpanController.publish!(f,first)
            Main.TailWorker.add!(Main.TailWorker.PUBLICATION_NS,publication_start)
        end))
        finish = edit(method(:finish!),:(ready = K.prepare!(f,columns,order,data)),quote
            upper_start = time_ns()
            ready = K.prepare!(f,columns,order,data)
            upper_entered = time_ns()
        end)
        finish = edit(finish,:(return nothing),quote
            Main.TailWorker.finish!(upper_start,upper_entered,prefix)
            return nothing
        end)
        fused = method(:fused!)
        if LIMIT>0
            Main.TailProbe.fixtures!()
            original = deepcopy(fused)
            original.args[1].args[1] = :original_fused!
            Core.eval(fusion,original)
            call = :(fused!(mode,data,f.upper,columns,order,sx,sy,K.CACHE.diagonal,f.column_order,prefix,result))
            finish = edit(finish,call,quote
                saved = Main.TailWorker.ACTIVE[] && Main.TailWorker.CALLS[]%97==0 ? copy(data) : nothing
                $call
                Main.TailProbe.compare!(saved,mode,f,columns,order,sx,sy,prefix,result)
            end)
        end
        statements = fused.args[end].args
        i = only(findall(x->Meta.isexpr(x,:for) && x.args[1]==:(slot = lastindex(columns):-1:(prefix+1)),statements))
        loop = ARM == "reference" ? statements[i] :
            :(Main.TailProbe.tail!(Val(5),data,mode,upper,columns,order,sx,sy,cache,prefix))
        statements[i] = quote
            tail_start = time_ns()
            $loop
            Main.TailWorker.add!(Main.TailWorker.TAIL_NS,tail_start)
        end
        Core.eval(fusion,fused)
        Core.eval(fusion,finish)
    end
    return nothing
end

function worker(ex)
    if Meta.isexpr(ex,:function) && ex.args[1] == :(main())
        if LIMIT > 0
            edit = Main.SparseElimination.replace_checked
            ex = edit(ex,:(options(typemax(Int))),:(options(Main.TailWorker.LIMIT)),3)
            ex = edit(ex,:(r.status == JS.OPTIMAL && d["original_primal_feasible"]),
                :(r.status == JS.ITERATION_LIMIT && r.statistics.iterations == Main.TailWorker.LIMIT))
            ex = edit(ex,:(cert[2] > 0 && cert[3] == 1 && ModeFailures[] == 0 &&
                           FactoryCounts[1] > 0 && !isnothing(LastType[])),
                :(ModeFailures[] == 0 && FactoryCounts[1] > 0 && !isnothing(LastType[])))
        end
        body = ex.args[end].args
        i = only(findall(==(:(fill!(FactoryCounts, 0))),body))
        insert!(body,i,:(Main.TailWorker.ACTIVE[]=true))
        i = findlast(==(:(persist(OUTPUT, d))),body)
        insert!(body,i,:(d["paired_upper_tail_full"]=Main.TailWorker.report()))
    elseif Meta.isexpr(ex,:try) && occursin("invokelatest(main)",string(ex.args[1]))
        body = ex.args[1].args
        i = only(findall(==(:(Main.PairedFusionIntegration.install!())),body))
        insert!(body,i+1,:(Main.TailWorker.install!()))
    end
    return ex
end

function loader(ex)
    Meta.isexpr(ex,:module) && ex.args[2] === :AdaptiveSpanIntegration || return ex
    method = only(x for x in ex.args[end].args if Meta.isexpr(x,:function) && x.args[1] == :(worker(ex)))
    body = method.args[end].args
    @assert last(body) == :(return ex)
    body[end] = :(return Main.TailWorker.worker(ex))
    return ex
end

end

Base.include(TailWorker.loader,Main,joinpath(TailWorker.CURRENT,"loader.jl"))
previous = SwapBoundaryIntegration.PREVIOUS
Base.include(AdaptiveSpanIntegration.entry,Main,joinpath(previous,"medium-worker.jl"))
