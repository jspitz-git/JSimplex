include("probes.jl")
module NightHarness
using SHA
const LIMIT=parse(Int,get(ENV,"FT_NIGHT_LIMIT","0"))
const CTX=Ref(SHA.SHA2_256_CTX())
const WORDS=zeros(UInt64,8)
const COUNT=Ref(0)
function observer(event,w)
    if event in (:pivot_completed,:flip_completed)
        vals=(UInt64(w.progress.iteration_offset),UInt64(w.iterations),
              reinterpret(UInt64,Int64(w.scratch.selected_row)),
              reinterpret(UInt64,Int64(w.scratch.selected_entering)),
              reinterpret(UInt64,Float64(w.scratch.last_primal_step)),
              reinterpret(UInt64,Float64(w.scratch.last_dual_step)),
              event===:pivot_completed ? UInt64(1) : UInt64(2),UInt64(w.refactorizations))
        for i in eachindex(WORDS)
            WORDS[i]=vals[i]
        end
        SHA.update!(CTX[],reinterpret(UInt8,WORDS))
        COUNT[]+=1
        if COUNT[]%256==0 || w.progress.iteration_offset+w.iterations>=LIMIT
            for field in (w.basis.basic_indices,w.primal,w.reduced_costs,w.pricing_weights)
                SHA.update!(CTX[],reinterpret(UInt8,field))
            end
        end
    end
    nothing
end

function configure_main(ex)
    body=ex.args[2].args
    if LIMIT>0
        timed=only(findall(x->x isa Expr && x.head===:(=) && x.args[1]===:t, body))
        body[timed]=:(t=@timed with_logger(NullLogger()) do
            JS._solve_diagnosed(problem,JS.SimplexDiagnostics(observer=Main.NightHarness.observer,kernel_timing=false);
                               options=options(Main.NightHarness.LIMIT),relax_integrality=true)
        end)
        state=only(x for x in body if x isa Expr && x.head===:(=) && x.args[1]===:opts)
        state.args[2]=:(options(Main.NightHarness.LIMIT))
        endpoint=only(findall(x->x isa Expr && x.head===:macrocall &&
                             occursin("r.status == JS.OPTIMAL",string(x)),body))
        body[endpoint]=:(@assert r.status in (JS.OPTIMAL, JS.ITERATION_LIMIT))
        cert=only(findall(x->x isa Expr && x.head===:macrocall && occursin("cert[2] > 0",string(x)),body))
        body[cert]=:(@assert ModeFailures[]==0 && FactoryCounts[1]>0 && !isnothing(LastType[]) &&
                             (r.status!=JS.OPTIMAL || (cert[2]>0 && cert[3]==1 && d["original_primal_feasible"])))
    end
    saved=findlast(x->x==:(persist(OUTPUT,d)),body)
    insert!(body,saved,quote
        d["night_arm"]=Main.NightProbes.ARM
        d["night_checks"]=sort!(string.(collect(Main.NightProbes.CHECKS)))
        if Main.NightHarness.LIMIT>0
            d["prefix_primal_sha256"]=isnothing(r.primal) ? "unavailable" :
                bytes2hex(sha256(reinterpret(UInt8,r.primal)))
            d["prefix_route_sha256"]=bytes2hex(SHA.digest!(Main.NightHarness.CTX[]))
            d["prefix_events"]=Main.NightHarness.COUNT[]
        end
    end)
    ex
end

function map_worker(ex,file)
    ex isa Expr || return ex
    if ex.head===:function && ex.args[1]==:(main())
        return configure_main(ex)
    elseif ex.head===:try && occursin("invokelatest(main)",string(ex.args[1]))
        return Expr(:block,:(Main.NightProbes.install!(JS,IS_AUDIT)),ex)
    elseif Main.NightProbes.FORWARD
        return Main.NightProbes.map_file(ex,file)
    end
    ex
end
end
const NIGHT_WORKER=ENV["FT_NIGHT_WORKER"]
Base.include(ex->NightHarness.map_worker(ex,NIGHT_WORKER),Main,NIGHT_WORKER)
