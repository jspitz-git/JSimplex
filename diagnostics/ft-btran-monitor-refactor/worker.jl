module BtranAlarmWorker

function install!()
    original = Meta.parse(Main.definition("dual_simplex","_dual_after_iteration!"))
    replace_ast = Main.FTBtranMonitorWorker.replace_ast
    edits = (
        :(_scheduled_refactor_reason(workspace,:dual)) =>
            :(Main.BtranAlarmRefactor.choose(workspace,_scheduled_refactor_reason(workspace,:dual))),
        :(recompute!(workspace; refactorize=true, caller_guard=stop_requested,
                     diagnostic_reason=_refactor_event(refactor_reason))) =>
            quote
                diagnostic_reason = refactor_reason === :btran_alarm ?
                    :refactor_other : _refactor_event(refactor_reason)
                recompute!(workspace; refactorize=true, caller_guard=stop_requested, diagnostic_reason)
                refactor_reason === :btran_alarm &&
                    Main.BtranAlarmRefactor.record!(workspace,completed_updates)
            end,
    )
    patched = original
    for (old,new) in edits
        hits = Ref(0)
        patched = replace_ast(patched,old,new,hits)
        @assert hits[] == 1
    end
    restored = patched
    for (old,new) in reverse(edits)
        hits = Ref(0)
        restored = replace_ast(restored,new,old,hits)
        @assert hits[] == 1
    end
    @assert isequal(restored,original)
    Core.eval(Main.JS,patched)
end

function worker_entry(ex)
    mapped = Main.FTBtranMonitorWorker.worker_entry(ex)
    if ex isa Expr && ex.head === :function && ex.args[1] == :(main())
        body = mapped.args[2].args
        saved = findlast(==(:(persist(OUTPUT,d))),body)
        @assert !isnothing(saved)
        insert!(body,saved,:(d["btran_alarm_refactorizations"] = Main.BtranAlarmRefactor.report()))
    elseif ex isa Expr && ex.head === :try && occursin("invokelatest(main)",string(ex.args[1]))
        return Expr(:block,:(Main.BtranAlarmWorker.install!()),mapped)
    end
    mapped
end

function monitor_entry(ex)
    if ex isa Expr && ex.head === :call && ex.args[1] == :(Base.include) &&
            ex.args[2] == :(FTBtranMonitorWorker.worker_entry)
        return quote
            Base.include(Main,joinpath(Main.BTRAN_ALARM_SUITE,"alarm-refactor.jl"))
            $(Expr(:call,ex.args[1],:(Main.BtranAlarmWorker.worker_entry),ex.args[3:end]...))
        end
    end
    ex
end

end

const BTRAN_ALARM_SUITE = @__DIR__
Base.include(BtranAlarmWorker.monitor_entry,Main,
             joinpath(@__DIR__,"../ft-ftran-history-integrated/reproduce/monitor-worker.jl"))
