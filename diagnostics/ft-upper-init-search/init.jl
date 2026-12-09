module NextUpper

using TOML
const LIMIT = parse(Int, get(ENV, "FT_NEXT_LIMIT", string(typemax(Int))))
const STRIDE = parse(Int, get(ENV, "FT_NEXT_STRIDE", "247"))
const SAMPLES = parse(Int, get(ENV, "FT_NEXT_SAMPLES", "48"))
const REPEATS = parse(Int, get(ENV, "FT_NEXT_REPEATS", "6"))
const APPLY = get(ENV, "FT_NEXT_APPLY", "")
const MODES = (:reference, :deferred, :direct, :combined)
const ACTIVE = Ref(false)
const CALLS = Ref(0)
const GAPS = Ref(0)
const ROWS = Dict{String,Any}[]
const PREPARE = :(JS._prepare_transpose_rhs!(f, rhs, order))
const NATIVE = :(return original_upper!(f, rhs, columns, order))

@inline function inactive_identity(column, id)
    ids = column.indices.ids
    return length(ids) == 1 && @inbounds(ids[1] == id && column.values[1] == 1.0)
end

function direct_gap(body)
    signed = only(x for x in body.args if Meta.isexpr(x, :block) &&
                  any(e -> Meta.isexpr(e, :for) && e.args[1] == :(id = c.uq), x.args))
    loop = only(x for x in signed.args if Meta.isexpr(x, :for) && x.args[1] == :(id = c.uq))
    branch = only(x for x in loop.args[2].args if Meta.isexpr(x, :if)).args[2]
    init, arithmetic = filter(x -> Meta.isexpr(x, :block), branch.args)
    init = deepcopy(init)
    before = length(init.args)
    filter!(x -> x != :(col = f.upper[j]) && x != :(diagonal = order.order[j]), init.args)
    @assert before - length(init.args) == 2
    arithmetic = Main.SparseElimination.replace_checked(arithmetic, :(value = f.work[diagonal]),
                                 :(value = ifelse(diagonal == seed, 1.0, 0.0)))
    return quote
        signs = Main.DiagonalSigns.ready!(c, f, columns, order)
        seed = order.order[first]
        # An inactive identity starts at +0 or at the unit seed. Active
        # columns take their initial value directly before the subtracts.
        Main.UpperSigns.initialize_zeros!(f.work, signs, (), seed)
        positions = order.positions
        sort!(c.uq; by=id -> (@inbounds positions[id]), alg=Base.Sort.QuickSort)
        for id in c.uq
            j = positions[id]
            col = f.upper[j]
            Main.NextUpper.inactive_identity(col, id) && continue
            diagonal = id
            $init
            $arithmetic
        end
    end
end

function defer_rhs!(ex, guard)
    body = ex.args[2].args
    i = findfirst(==(guard), body)
    prefix = Expr(:block, body[1:i-1]...)
    # Environment, short suffix and dense reach each need their original RHS.
    prefix = Main.SparseElimination.replace_checked(prefix, NATIVE,
                       Expr(:block, PREPARE, NATIVE), 3)
    ex.args[2].args = [prefix.args; body[i:end]]
    return ex
end

function definition(original, mode)
    ex = deepcopy(original)
    ex.args[1].args[1] = Symbol(:upper_, mode, :_rhs!)
    condition = :(Main.UpperDiagonalShortcut.eligible(f, columns))
    guard = only(x for x in ex.args[2].args if Meta.isexpr(x, :block) &&
                 any(y -> Meta.isexpr(y, :if) && y.args[1] == condition, x.args))
    eligible = only(x for x in guard.args if Meta.isexpr(x, :if) && x.args[1] == condition)
    deferred = mode in (:deferred, :combined)
    direct = mode in (:direct, :combined)
    if deferred || direct
        # The certified sweep is the last statement of the eligibility arm.
        gate = only(x for x in collect_ast(eligible.args[2]) if Meta.isexpr(x, :if) &&
                    x.args[1] == Main.UpperSigns.GAP_CONDITION)
        direct && (gate.args[2] = direct_gap(gate.args[2]))
        if deferred
            gate.args[3] = Expr(:block, PREPARE, gate.args[3])
            eligible.args[3] = Expr(:block, PREPARE, eligible.args[3])
            # Existing nonfinite recovery already reinitializes the RHS.
            defer_rhs!(ex, guard)
        end
    end
    deferred || pushfirst!(ex.args[2].args, PREPARE)
    return ex
end

function route_entry(ex)
    Meta.isexpr(ex, :module) && ex.args[2] === :SparseRoute || return ex
    body = ex.args[end].args
    upper = only(x for x in body if Meta.isexpr(x, :function) && x.args[1] == :(upper!(f, rhs, columns, order)))
    append!(body, (definition(upper, mode) for mode in MODES))
    if isempty(APPLY)
        hits = Ref(0)
        Main.UpperSigns.map_gap(upper, e -> quote
            Main.NextUpper.ACTIVE[] && length(f.work) > 1024 && (Main.NextUpper.GAPS[] += 1)
            $e
        end, hits)
        @assert hits[] == 1
        pushfirst!(upper.args[2].args, :(Main.NextUpper.observe!(f, rhs, columns, order)))
    else
        @assert Symbol(APPLY) in MODES
    end
    return ex
end

function install_driver!(J)
    ex = Main.CapturePermutation.unit_driver(Main.INSTALLED_BTRAN_AST)
    kernel = Symbol(:upper_, APPLY, :_rhs!)
    prepared = :(_prepare_transpose_rhs!(factor, source, order))
    solve = :(_transpose_upper_for_rhs!(factor, source, _dense_upper_columns(factor), order))
    # Retain the original fallbacks, including route-disabled oracle calls.
    function switch(x)
        x isa Expr || return x
        if x.head === :block
            i = findfirst(==(prepared), x.args)
            if i !== nothing
                j = only(findall(==(solve), x.args))
                @assert all(s -> s isa LineNumberNode, x.args[i+1:j-1])
                splice!(x.args, i:j, [quote
                    if Main.SparseRoute.ENABLED[] && source isa _UnitTransposeRHS{Float64}
                        Main.SparseRoute.$kernel(factor, source, _dense_upper_columns(factor), order)
                    else
                        $prepared
                        $solve
                    end
                end])
                return x
            end
        end
        return Expr(x.head, map(switch, x.args)...)
    end
    @assert count(==(prepared), collect_ast(ex)) == 1
    patched = switch(deepcopy(ex))
    @assert count(==(prepared), collect_ast(patched)) == 1
    @assert count(x -> Meta.isexpr(x, :call) && x.args[1] == :(Main.SparseRoute.$kernel),
                  collect_ast(patched)) == 1
    Core.eval(J, patched)
    return nothing
end

function collect_ast(ex)
    items = Any[]
    function visit(x)
        push!(items, x)
        x isa Expr && foreach(visit, x.args)
        return nothing
    end
    visit(ex)
    return items
end

function trial!(kernel::F, f, rhs, columns, order, repeats) where F
    elapsed = UInt64(0)
    state = Main.SparseRoute.context(f)
    for _ in 1:repeats
        state.active = false
        start = time_ns()
        kernel(f, rhs, columns, order)
        elapsed += time_ns() - start
    end
    return elapsed
end

bits(x) = reinterpret(UInt64, x)

@noinline function sample!(f, rhs, columns, order)
    route = Main.SparseRoute
    kernels = (route.upper_reference_rhs!, route.upper_deferred_rhs!,
               route.upper_direct_rhs!, route.upper_combined_rhs!)
    state = route.context(f)
    trial!(kernels[1], f, rhs, columns, order, 2)
    expected = copy(f.work)
    sparse = state.active
    selected = sparse ? copy(state.uq) : Int[]
    gaps = sparse && length(selected) <= 128 && 64 * length(selected) <= length(columns)
    for kernel in kernels
        trial!(kernel, f, rhs, columns, order, 2)
        @assert bits(f.work) == bits(expected) && state.active == sparse
        @assert !sparse || (length(state.uq) == length(selected) && all(id -> state.upper[id], selected))
    end
    measures = Dict{String,Any}[]
    for pair in ((1, 2), (1, 3), (1, 4), (4, 1), (3, 1), (2, 1))
        for i in pair
            t = @timed trial!(kernels[i], f, rhs, columns, order, REPEATS)
            @assert bits(f.work) == bits(expected)
            push!(measures, Main.UpperSigns.reading(string(MODES[i]), t))
        end
    end
    push!(ROWS, Dict("call"=>CALLS[], "dimension"=>length(f.work), "age"=>length(f.updates),
                    "columns"=>length(columns), "queue"=>length(selected), "sparse"=>sparse,
                    "gaps"=>gaps, "repeats"=>REPEATS, "measurements"=>measures))
    state.active = false
    Main.JS._prepare_transpose_rhs!(f, rhs, order)
    return nothing
end

@inline function observe!(f, rhs, columns, order)
    if ACTIVE[] && length(f.work) > 1024
        CALLS[] += 1
        if length(ROWS) < SAMPLES && CALLS[] % STRIDE == 0
            sample!(f, rhs, columns, order)
        end
    end
    return nothing
end

function output!()
    open(Main.OUTPUT * ".init.toml", "w") do io
        TOML.print(io, Dict("rows"=>ROWS, "calls"=>CALLS[], "gaps_calls"=>GAPS[], "apply"=>APPLY))
    end
    return nothing
end

function worker_entry(ex)
    Meta.isexpr(ex, :function) && ex.args[1] == :(main()) || return ex
    body = ex.args[2].args
    start = only(findall(==(:(fill!(FactoryCounts, 0))), body))
    insert!(body, start, :(Main.NextUpper.ACTIVE[] = isempty(Main.NextUpper.APPLY)))
    finish = findlast(==(:(persist(OUTPUT, d))), body)
    insert!(body, finish, :(Main.NextUpper.output!()))
    if LIMIT < typemax(Int)
        edit = Main.SparseElimination.replace_checked
        ex = edit(ex, :(options(typemax(Int))), :(options(Main.NextUpper.LIMIT)), 3)
        ex = edit(ex, :(r.status == JS.OPTIMAL && d["original_primal_feasible"]),
            :(r.status == JS.ITERATION_LIMIT && r.statistics.iterations == Main.NextUpper.LIMIT))
        ex = edit(ex, :(cert[2] > 0 && cert[3] == 1 && ModeFailures[] == 0 &&
                     FactoryCounts[1] > 0 && !isnothing(LastType[])),
            :(ModeFailures[] == 0 && FactoryCounts[1] > 0 && !isnothing(LastType[])))
    end
    return ex
end

function cache_entry(ex)
    Meta.isexpr(ex, :module) && ex.args[2] === :DiagonalSigns || return ex
    body = ex.args[end].args
    route = only(x for x in body if Meta.isexpr(x, :function) && x.args[1] == :(route_entry(ex)))
    @assert last(route.args[2].args) == :(return Expr(:toplevel, ex, :(Main.DiagonalSigns.install_index!(JS, ChainFT))))
    route.args[2].args[end] = :(return Expr(:toplevel, Main.NextUpper.route_entry(ex),
                                           :(Main.DiagonalSigns.install_index!(JS, ChainFT))))
    if !isempty(APPLY)
        pushfirst!(route.args[2].args, quote
            if ex == :(install_route!())
                return Expr(:block, ex, :(Main.NextUpper.install_driver!(JS)))
            end
        end)
    end
    worker = only(x for x in body if Meta.isexpr(x, :function) && x.args[1] == :(worker_entry(ex)))
    @assert last(worker.args[2].args) == :(return ex)
    worker.args[2].args[end] = :(return Main.NextUpper.worker_entry(ex))
    return ex
end

function entry(ex)
    if ex == :(include("cache.jl"))
        path = joinpath(@__DIR__, "../ft-upper-signs-full/reproduce/cache.jl")
        return :(Base.include(Main.NextUpper.cache_entry, Main, $path))
    end
    return ex
end

end
