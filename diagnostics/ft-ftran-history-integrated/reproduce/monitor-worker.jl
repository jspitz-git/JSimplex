# Optional diagnostics entry point for the pinned direct FT prototype.
include("btran-monitor.jl")

module FTBtranMonitorWorker

function replace_ast(ex, old, new, hits)
    if ex == old
        hits[] += 1
        return new
    end
    ex isa Expr ? Expr(ex.head,map(x->replace_ast(x,old,new,hits),ex.args)...) : ex
end

function install_correction!()
    original = Meta.parse(Main.definition("legacy_dual_correction","_try_native_dual_correction!"))
    old = :(_timed_simplex(workspace, transposed ? :btran : :ftran))
    new = :(Main.FTBtranMonitor.timed(workspace,transposed))
    hits = Ref(0)
    patched = replace_ast(original,old,new,hits)
    @assert hits[] == 1 && isequal(original,replace_ast(patched,new,old,hits)) && hits[] == 2
    Core.eval(Main.JS,patched)
end

function install_dual!(original)
    ex = deepcopy(original)
    body = ex.args[2].args
    pos = only(findall(==(:(_simplex_event!(workspace,:pivot_completed))),body))
    insert!(body,pos+1,:(Main.FTBtranMonitor.commit!(workspace)))
    restored = deepcopy(ex)
    deleteat!(restored.args[2].args,pos+1)
    @assert isequal(restored,original)
    Core.eval(Main.JS,ex)
end

function light_entry(ex)
    ex == :(Core.eval(JS,Meta.parse(source))) &&
        return :(Main.FTBtranMonitorWorker.install_dual!(Meta.parse(source)))
    ex isa Expr ? Expr(ex.head,map(light_entry,ex.args)...) : ex
end

function monitor_main!(ex)
    body = ex.args[2].args
    idx = only(findall(x->x isa Expr && x.head === :(=) && x.args[1] === :t,body))
    timed_solve = body[idx]
    body[idx] = quote
        Main.FTBtranMonitor.start!()
        local t
        try
            $timed_solve
        finally
            Main.FTBtranMonitor.stop!()
        end
    end
    saved = findlast(==(:(persist(OUTPUT,d))),body)
    @assert !isnothing(saved)
    insert!(body,saved,:(d["btran_monitor"] = Main.FTBtranMonitor.report()))
    ex
end

function worker_entry(ex)
    if ex == :(load_kernel("light.jl"))
        return :(Base.include(Main.FTBtranMonitorWorker.light_entry, Main, joinpath(KERNEL_DIR,"light.jl")))
    elseif ex isa Expr && ex.head === :toplevel
        return Expr(:toplevel,map(worker_entry,ex.args)...)
    elseif ex isa Expr && ex.head === :function && ex.args[1] == :(main())
        return monitor_main!(ex)
    elseif ex isa Expr && ex.head === :try && occursin("invokelatest(main)",string(ex.args[1]))
        return Expr(:block,:(Main.FTBtranMonitorWorker.install_correction!()),ex)
    end
    ex
end

end

Base.include(FTBtranMonitorWorker.worker_entry, Main, joinpath(@__DIR__,"worker.jl"))
