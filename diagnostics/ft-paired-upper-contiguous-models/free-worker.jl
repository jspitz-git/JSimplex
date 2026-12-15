# The MIPLib models use free-format MPS. Keep the same trace, solver and timers.
function free_input(ex)
    Meta.isexpr(ex, :module) && ex.args[2] === :ContiguousFullWorker || return ex
    method = only(x for x in ex.args[end].args if Meta.isexpr(x, :function) && x.args[1] == :(worker(ex)))
    statements = method.args[end].args
    @assert last(statements) == :(return ex)
    insert!(statements, length(statements), quote
        if Meta.isexpr(ex, :function) && ex.args[1] == :(main())
            body = ex.args[end].args
            i = only(findall(==(:(problem = JS.read_mps(input))), body))
            body[i] = :(problem = JS.read_mps(input; format=:free))
        end
    end)
    return ex
end

Base.include(free_input, Main, joinpath(@__DIR__, "../ft-paired-upper-contiguous-full/worker.jl"))
