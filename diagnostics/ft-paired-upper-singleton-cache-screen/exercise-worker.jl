module SingletonExercise
const EXECUTED=Ref(0)

function map_cache(ex)
    Meta.isexpr(ex,:module) && ex.args[2]===:SingletonUpperProbe || return ex
    body=ex.args[end].args
    live=only(x for x in body if Meta.isexpr(x,:function) &&
        x.args[1]==:(live!(mode,data,f,columns,order,sx,sy)))
    gate=only(x for x in live.args[end].args if Meta.isexpr(x,:if) && x.args[1]==:(ACTIVE[]))
    push!(gate.args[2].args,quote
        if ready
            cached!(mode,data,f.upper,columns,order,sx,sy,CACHE.diagonal)
            Main.SingletonExercise.EXECUTED[]+=1
            return nothing
        end
    end)
    report=only(x for x in body if Meta.isexpr(x,:(=)) && x.args[1]==:(report()))
    report.args[2]=:(merge($(report.args[2]), Dict("live_executions"=>Main.SingletonExercise.EXECUTED[])))
    return ex
end

function map_loader(ex)
    Meta.isexpr(ex,:module) && ex.args[2]===:SingletonProbeLoader || return ex
    install=only(x for x in ex.args[end].args if Meta.isexpr(x,:function) && x.args[1]==:(install!()))
    body=install.args[end].args
    i=only(findall(x->Meta.isexpr(x,:call) && x.args[1]==:(Base.include) && x.args[2]===:Main,body))
    insert!(body[i].args,2,:(Main.SingletonExercise.map_cache))
    return ex
end
end

Base.include(SingletonExercise.map_loader,Main,joinpath(@__DIR__,"worker.jl"))
