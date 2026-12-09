include("../../ft-upper-lazy-zeros/kernel.jl")
Base.include(ex -> Meta.isexpr(ex, :module) ? ex : :(nothing), Main,
             joinpath(@__DIR__, "../../ft-upper-init-search/init.jl"))

module LazyLive

include("../../ft-upper-lazy-zeros-full/recovery.jl")

const AUDIT_MODE = ARGS[2] == "audit"
const STATS = get(ENV, "FT_LAZY_LIVE_STATS", "0") == "1"
const CALLS = Ref(0)
const ENTRIES = Ref(0)
const INSTALLED = Ref(false)

@inline function compatible(destination, f, rhs, order)
    J = Main.JS
    base = f.base
    return base isa J.TrialLowerBackend && isnothing(base.diagonal) && isnothing(base.fallback) &&
           destination !== f.spike && destination !== f.joint.row &&
           Main.CapturePermutation.available(f, rhs, order)
end

function finish_definition(original)
    ex = deepcopy(original)
    ex.args[1] = :(finish_lazy!(destination,f,order,c,capture_rhs))
    edit = Main.SparseElimination.replace_checked
    body = ex.args[2].args
    sync = only(findall(==(:(cache = isnothing(capture_rhs) ? JS._sync_triangular_rows!(f) :
          Main.CapturePermutation.sync!(f,capture_rhs,order))), body))
    body[sync] = :(cache = Main.LazyLive.sync_with_capture!(
          () -> JS._sync_triangular_rows!(f), () -> Main.ChainFT.capture!(f,capture_rhs,order), f, c))
    capture = only(findall(x -> Meta.isexpr(x, :if) && x.args[1] == :(isnothing(capture_rhs)), body))
    @assert filter(x -> !(x isa LineNumberNode), body[capture].args[3].args) ==
        [:(Main.CapturePermutation.capture_and_permute!(f,capture_rhs,order,cache))]
    body[capture] = :(Main.CapturePermutation.capture_lazy_and_permute!(f,capture_rhs,order,cache,c))
    # The unchanged full oracle compares this temporary as well as the output.
    # An audit observes the logical U transpose vector after the lazy copy.
    lower = only(findall(==(:(lower!(destination,f.base,source,c))), body))
    insert!(body, lower, :(if Main.LazyLive.AUDIT_MODE && Main.FullOracle.ACTIVE[]
        Main.LazyUpper.materialize!(f.work, c.upper, c.signs)
    end))
    for fn in (:(Main.GroupedHistory.original_finish!), :original_finish!)
        original_return = :(return $fn(destination,f,order))
        ex = edit(ex, original_return,
                  :(return Main.LazyLive.recover!(() -> $fn(destination,f,order), f, c)))
    end
    return ex
end

function install_capture!()
    path = joinpath(@__DIR__, "../../ft-ftran-history-integrated/reproduce/capture-permutation.jl")
    mod = only(x for x in Meta.parseall(read(path, String)).args if Meta.isexpr(x, :module))
    definition = only(x for x in mod.args[end].args if Meta.isexpr(x, :macrocall) &&
        Meta.isexpr(x.args[end], :function) && x.args[end].args[1] == :(capture_and_permute!(f, rhs, order, cache)))
    fn = definition.args[end]
    fn.args[1] = :(capture_lazy_and_permute!(f, rhs, order, cache, upper))
    fn.args[2] = Main.SparseElimination.replace_checked(fn.args[2],
        :(copy_both!(c.row, f.spike, f.work, order.order, cache.order)),
        :(Main.LazyUpper.copy_both!(c.row, f.spike, f.work, order.order, cache.order, upper.upper, upper.signs)))
    Core.eval(Main.CapturePermutation, definition)
    return nothing
end

function install_driver!()
    install_capture!()
    J = Main.JS
    ex = Main.CapturePermutation.unit_driver(Main.INSTALLED_BTRAN_AST)
    prepared = :(_prepare_transpose_rhs!(factor, source, order))
    solve = :(_transpose_upper_for_rhs!(factor, source, _dense_upper_columns(factor), order))
    hits = Ref(0)
    function switch(x)
        x isa Expr || return x
        if x.head === :block
            first = findfirst(==(prepared), x.args)
            if !isnothing(first)
                last = only(findall(==(solve), x.args))
                @assert all(s -> s isa LineNumberNode, x.args[first+1:last-1])
                hits[] += 1
                splice!(x.args, first:last, [quote
                    if Main.SparseRoute.ENABLED[] && source isa _UnitTransposeRHS{Float64}
                        columns = _dense_upper_columns(factor)
                        if Main.LazyLive.compatible(destination, factor, source, order)
                            if Main.SparseRoute.upper_lazy_zeros!(factor, source, columns, order) === true
                                c = Main.SparseRoute.context(factor)
                                factor.joint.valid = false
                                if Main.LazyLive.STATS
                                    Main.LazyLive.CALLS[] += 1
                                    Main.LazyLive.ENTRIES[] += length(c.uq)
                                end
                                return Main.SparseRoute.finish_lazy!(destination, factor, order, c, source)
                            end
                        else
                            $prepared
                            _transpose_upper_for_rhs!(factor, source, columns, order)
                        end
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
    patched = switch(deepcopy(ex))
    @assert hits[] == 1
    Core.eval(J, patched)
    INSTALLED[] = true
    return nothing
end

function candidate_definition(original)
    # Start with the prior, tested deferred preparation: every fallback
    # gets the original RHS. Replace only the sparse sign-template arm.
    ex = Main.NextUpper.definition(original, :deferred)
    ex.args[1].args[1] = :upper_lazy_zeros!
    hits = Ref(0)
    Main.UpperSigns.map_gap(ex, body -> begin
        init = :(Main.UpperSigns.initialize_zeros!(f.work, signs, c.uq, order.order[first]))
        edit = Main.SparseElimination.replace_checked
        body = edit(body, init, :(Main.LazyUpper.prepare_reached!(f.work, c.uq, order.order[first])))
        body = edit(body, :(f.work[ids[k]]), :(Main.LazyUpper.value_at(f.work, c.upper, signs, ids[k])))
        push!(body.args, :(lazy = true))
        body
    end, hits)
    @assert hits[] == 1
    pushfirst!(ex.args[2].args, :(local lazy = false))
    push!(ex.args[2].args, :(return lazy))
    return ex
end

function route_entry(ex)
    block = only(e for e in ex.args if Meta.isexpr(e, :module) && e.args[2] === :SparseRoute)
    body = block.args[end].args
    upper = only(e for e in body if Meta.isexpr(e, :function) && e.args[1] == :(upper!(f, rhs, columns, order)))
    finish = only(e for e in body if Meta.isexpr(e, :function) &&
                  e.args[1] == :(finish!(destination,f,order,c,capture_rhs=nothing)))
    append!(body, (candidate_definition(upper), finish_definition(finish)))
    return ex
end

function worker_entry(ex)
    if Meta.isexpr(ex, :function) && ex.args[1] == :(main())
        body = ex.args[2].args
        start = only(findall(==(:(fill!(FactoryCounts, 0))), body))
        STATS && insert!(body, start, :(Main.LazyLive.CALLS[] = Main.LazyLive.ENTRIES[] = 0))
        finish = findlast(==(:(persist(OUTPUT, d))), body)
        insert!(body, finish, :(d["lazy_zeros_live"] = Dict("installed"=>Main.LazyLive.INSTALLED[],
            "counted"=>Main.LazyLive.STATS, "calls"=>Main.LazyLive.CALLS[], "reached"=>Main.LazyLive.ENTRIES[])))
    elseif Meta.isexpr(ex, :try) && occursin("invokelatest(main)", string(ex.args[1]))
        start = ex.args[1]
        hook = :(IS_CANDIDATE && Main.LazyLive.install_driver!())
        any(==(hook), start.args) || pushfirst!(start.args, hook)
    elseif Meta.isexpr(ex, :toplevel)
        return Expr(:toplevel, map(worker_entry, ex.args)...)
    end
    return ex
end

function map_support(ex)
    Meta.isexpr(ex, :module) && ex.args[2] === :SupportRefresh || return ex
    definitions = ex.args[end].args
    routing = only(e for e in definitions if Meta.isexpr(e, :function) && e.args[1] == :(add_context(ex)))
    @assert last(routing.args[2].args) == :(return ex)
    routing.args[2].args[end] = :(return Main.LazyLive.route_entry(ex))
    worker = only(e for e in definitions if Meta.isexpr(e, :function) && e.args[1] == :(worker_entry(ex)))
    @assert last(worker.args[2].args) == :(return ex)
    worker.args[2].args[end] = :(return Main.LazyLive.worker_entry(ex))
    return ex
end

function entry(ex)
    if ex == :(include("support-refresh.jl"))
        path = joinpath(@__DIR__, "../../ft-upper-support-integrated/reproduce/support-refresh.jl")
        return :(Base.include(Main.LazyLive.map_support, Main, $path))
    end
    return ex
end

end
