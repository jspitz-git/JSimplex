module FullSolveInput

function map_worker(ex)
    if ex isa Expr && ex.head === :function && ex.args[1] == :(main())
        statements = ex.args[2].args
        input = :(input=joinpath(SUITE,"inputs",PROBLEM*".mps"))
        i = only(findall(==(input),statements))
        statements[i] = :(input=ENV["FT_MODEL_PATH"])
        warm = only(findall(x -> x isa Expr && x.head === :(=) && x.args[1] === :warm,statements))
        insert!(statements,warm,:(println("INPUT ",PROBLEM," rows=",size(problem.A,1),
                                         " columns=",size(problem.A,2));flush(stdout)))
    end
    ex
end

end

Base.include(FullSolveInput.map_worker, Main,
             joinpath(@__DIR__,"../ft-ftran-history-integrated/reproduce/worker.jl"))
