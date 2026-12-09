# Compare the integrated transforms with the full-solve benchmark candidate.
# Allow loader changes, removal of the screen limit, and audit-only materialization.
const SUITES = dirname(dirname(@__DIR__))

function module_body(path, name)
    ast = Meta.parseall(read(path, String))
    return only(e for e in ast.args if Meta.isexpr(e, :module) && e.args[2] == name).args[end]
end

normalize(x::LineNumberNode) = LineNumberNode(0, :source)
normalize(x::Expr) = Expr(x.head, map(normalize, x.args)...)
normalize(x) = x

function definitions(body)
    methods = Dict{Symbol,Expr}()
    for statement in body.args
        if Meta.isexpr(statement, :macrocall) && statement.args[1] == Symbol("@inline")
            statement = statement.args[end]
        end
        Meta.isexpr(statement, :function) || continue
        expression = normalize(statement)
        methods[expression.args[1].args[1]] = expression
    end
    return methods
end

const integrated_body = module_body(joinpath(@__DIR__, "lazy-zeros.jl"), :LazyLive)
@assert (:(const AUDIT_MODE = ARGS[2] == "audit")) in integrated_body.args
const integrated = definitions(integrated_body)
const trial = definitions(module_body(joinpath(SUITES, "ft-upper-lazy-zeros-full/worker.jl"), :LazyLive))
const search = definitions(module_body(joinpath(SUITES, "ft-upper-lazy-zeros/worker.jl"), :LazyUpperSearch))

for name in (:compatible, :install_driver!, :map_support)
    @assert integrated[name] == trial[name] name
end
@assert integrated[:candidate_definition] == search[:candidate_definition]

for (name, lines) in ((:install_capture!, ("ft-ftran-history-integrated/reproduce/capture-permutation.jl",)),
                      (:entry, ("ft-upper-support-integrated/reproduce/support-refresh.jl",)))
    measured = deepcopy(trial[name])
    # Normalize the path relative to the diagnostics directory.
    function relocate(x)
        if x isa String
            return any(p -> x == "../" * p, lines) ? "../" * x : x
        end
        return x isa Expr ? Expr(x.head, map(relocate, x.args)...) : x
    end
    @assert integrated[name] == relocate(measured) name
end

function strip_screen_limit(x)
    x isa Expr || return x
    x.head === :block && return Expr(:block, map(strip_screen_limit, filter(x.args) do statement
        !(Meta.isexpr(statement, :if) && statement.args[1] == :(LIMIT < typemax(Int)))
    end)...)
    return Expr(x.head, map(strip_screen_limit, x.args)...)
end

function ignore_lines(x)
    x isa Expr || return x
    return Expr(x.head, map(ignore_lines, filter(a -> !(a isa LineNumberNode), x.args))...)
end

const audit_materialization = :(if Main.LazyLive.AUDIT_MODE && Main.FullOracle.ACTIVE[]
    Main.LazyUpper.materialize!(f.work, c.upper, c.signs)
end)
const integrated_finish = ignore_lines(integrated[:finish_definition])
const expected_insertion = :(insert!(body, lower, $(Expr(:quote, audit_materialization))))
const expected_anchor = :(lower = only(findall(==(:(lower!(destination,f.base,source,c))), body)))
for edit in (ignore_lines(expected_anchor), ignore_lines(expected_insertion))
    deleteat!(integrated_finish.args[2].args, only(findall(==(edit), integrated_finish.args[2].args)))
end
@assert integrated_finish == ignore_lines(trial[:finish_definition])

@assert ignore_lines(integrated[:worker_entry]) == ignore_lines(strip_screen_limit(trial[:worker_entry]))
println("Integrated solve transforms match the timed candidate.")

