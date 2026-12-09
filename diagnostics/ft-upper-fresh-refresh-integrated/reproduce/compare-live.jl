# Check that plain-mode integration carries the measured numerical transforms.
const SUITES = dirname(dirname(@__DIR__))

function definitions(path)
    ast = Meta.parseall(read(path, String))
    body = only(e for e in ast.args if Meta.isexpr(e, :module) && e.args[2] === :FreshUpper).args[end]
    methods = Dict{Symbol,Expr}()
    for statement in body.args
        if Meta.isexpr(statement, :macrocall) && statement.args[1] == Symbol("@inline")
            statement = statement.args[end]
        end
        Meta.isexpr(statement, :function) || continue
        expression = without_lines(statement)
        methods[expression.args[1].args[1]] = expression
    end
    return methods
end

without_lines(x) = x
without_lines(x::Expr) = Expr(x.head, map(without_lines, filter(a -> !(a isa LineNumberNode), x.args))...)

const integrated = definitions(joinpath(@__DIR__, "fresh-refresh.jl"))
const measured = definitions(joinpath(SUITES, "ft-upper-fresh-refresh/worker.jl"))
for name in (:eligible, :reset_index!, :add_context, :wrap_support, :entry, :lazy_module)
    @assert integrated[name] == measured[name] name
end

function remove_stats(x)
    x isa Expr || return x
    if Meta.isexpr(x, :if) && x.args[1] === :FUSED
        return remove_stats(x.args[2])
    elseif x.head === :block
        statements = Any[]
        for statement in x.args
            if (Meta.isexpr(statement, :if) && statement.args[1] === :measured) ||
               (Meta.isexpr(statement, :&&) && statement.args[1] in (:AUDIT, :STATS, :measured)) ||
               statement == :(measured = ACTIVE[]) ||
               statement == :(started = measured ? time_ns() : UInt64(0))
                continue
            end
            normalized = remove_stats(statement)
            if Meta.isexpr(normalized, :block)
                append!(statements, normalized.args)
            else
                push!(statements, normalized)
            end
        end
        return Expr(:block, statements...)
    end
    return Expr(x.head, map(remove_stats, x.args)...)
end

@assert remove_stats(integrated[:unsigned!]) == remove_stats(measured[:unsigned!])
const original_rebuild = :(ACTIVE[] || return Main.DiagonalSigns.rebuild!(c, f, columns, order))
const benchmark_rebuild = deepcopy(measured[:rebuild_or_use!])
const body = benchmark_rebuild.args[2].args
const i = only(findall(==(original_rebuild), body))
const branch = only(x for x in body[1:i-1] if Meta.isexpr(x, :if))
@assert branch.args[1] == :(FUSED && first)
branch.args[1] = :first
deleteat!(branch.args[2].args, only(findall(==(:(ACTIVE[] && (USES[] += 1))), branch.args[2].args)))
splice!(body, i:length(body), [original_rebuild.args[2]])
@assert remove_stats(integrated[:rebuild_or_use!]) == benchmark_rebuild

const benchmark_install = deepcopy(measured[:install!])
const installation = benchmark_install.args[2].args
for statement in (:(dirty.args[1] = :(_fresh_bench_dirty!(f))),
                  :(Core.eval(Main.DiagonalSigns, :(dirty!(f) = Main.FreshUpper.dirty!(f)))))
    deleteat!(installation, only(findall(==(without_lines(statement)), installation)))
end
@assert integrated[:install!] == benchmark_install

println("Integrated plain solve transforms match the timed fresh-refresh candidate.")
