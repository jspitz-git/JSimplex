module BtranStages

const FUSED = get(ENV, "FT_FUSED_CAPTURE", "0") == "1"
FUSED && Base.include(Main, joinpath(@__DIR__, "fused.jl"))

const LABELS = (:btran, :rhs, :upper, :upper_columns, :upper_graph, :upper_sparse,
                :upper_native, :history_sync, :history_permute, :history_replay, :lower, :capture, :fused_capture)
const NS = zeros(UInt64, length(LABELS))
const SELF = similar(NS)
const CALLS = zeros(Int, length(LABELS))
const WORK = similar(CALLS)
const CHILD = zeros(UInt64, 32)
const DEPTH = Ref(0)
const ACTIVE = Ref(false)
const HOOKS = Dict{String,Int}()

function reset!()
    @assert DEPTH[] == 0
    for a in (NS, SELF, CALLS, WORK)
        fill!(a, 0)
    end
    ACTIVE[] = true
end

@inline function enter(id)
    ACTIVE[] && (id == 1 || DEPTH[] > 0) || return UInt64(0)
    depth = DEPTH[] += 1
    CHILD[depth] = 0
    time_ns()
end

@inline function leave(id, t, work)
    iszero(t) && return nothing
    elapsed = time_ns() - t
    depth = DEPTH[]
    @assert elapsed >= CHILD[depth]
    NS[id] += elapsed
    SELF[id] += elapsed - CHILD[depth]
    CALLS[id] += 1
    WORK[id] += work
    depth > 1 && (CHILD[depth-1] += elapsed)
    DEPTH[] -= 1
    nothing
end

function clock(body, label, work=0)
    id = only(findall(==(label), LABELS))
    token = gensym(:btran_clock)
    block = Expr(:block, :(local $token = Main.BtranStages.enter($id)),
                 Expr(:try, body, false, false, :(Main.BtranStages.leave($id, $token, $work))))
    @assert isequal(block.args[2].args[1], body)
    HOOKS[string(label)] = get(HOOKS, string(label), 0) + 1
    block
end

function report()
    ACTIVE[] = false
    @assert DEPTH[] == 0
    Dict("hooks"=>copy(HOOKS), "fused"=>FUSED, "stages"=>Dict(string(label)=>Dict("self_ns"=>SELF[id],
         "inclusive_ns"=>NS[id], "calls"=>CALLS[id], "work"=>WORK[id])
         for (id, label) in enumerate(LABELS)))
end

is_call(ex, f) = ex isa Expr && ex.head === :call && ex.args[1] == f
function method_name(ex)
    ex isa Expr && ex.head === :function || return nothing
    sig = ex.args[1]
    while sig isa Expr && sig.head in (:where, :(::))
        sig = sig.args[1]
    end
    sig isa Expr && sig.head === :call || return nothing
    name = sig.args[1]
    name isa Expr && name.head === :. ? name.args[end].value : name
end

const TRANSPOSED_CALLS = Dict(:_prepare_transpose_rhs! => :rhs,
                              :_transpose_upper_for_rhs! => :upper,
                              :_dense_upper_columns => :upper_columns,
                              :(Main.ChainFT.capture!) => :capture)
function transposed_calls(ex)
    ex isa Expr || return ex
    rewritten = Expr(ex.head, map(transposed_calls, ex.args)...)
    ex.head === :call || return rewritten
    label = get(TRANSPOSED_CALLS, ex.args[1], nothing)
    isnothing(label) ? rewritten : clock(rewritten, label)
end

function history(ex; sparse)
    body = deepcopy(ex.args[2])
    check = zeros(Int, 3)
    function visit(x)
        x isa Expr || return x
        if is_call(x, sparse ? :(JS._sync_triangular_rows!) : :_sync_triangular_rows!)
            check[1] += 1
            return clock(x, :history_sync)
        end
        if x.head === :for
            range = x.args[1].args[2]
            if range == :(eachindex(cache.order))
                check[2] += 1
                return clock(x, :history_permute, :(length(cache.order)))
            end
            if range == :(Iterators.reverse(cache.operations))
                check[3] += 1
                return clock(x, :history_replay, sparse ? :(history_scanned) : :(length(cache.operations)))
            end
        end
        Expr(x.head, map(visit, x.args)...)
    end
    body = visit(body)
    @assert check == [1,1,1] (ex.args[1], check)
    Expr(:function, ex.args[1], body)
end

function sparse_upper(ex)
    body = deepcopy(ex.args[2])
    graph = only(findall(s -> s isa Expr && s.head === :while &&
                         s.args[1] == :(cursor <= length(c.uq)), body.args))
    sweep = only(findall(s -> s isa Expr && s.head === :for && s.args[1] == :(j = columns), body.args))
    body.args[graph] = clock(body.args[graph], :upper_graph)
    body.args[sweep] = clock(transposed_calls(body.args[sweep]), :upper_sparse)
    Expr(:function, ex.args[1], body)
end

function observe(ex, origin)
    name = method_name(ex)
    name === :transpose_solve! && return Expr(:function, ex.args[1], clock(transposed_calls(ex.args[2]), :btran))
    if name === :_sr_saved_transpose!
        original = Expr(:function, ex.args[1], transposed_calls(ex.args[2]))
        if FUSED
            extra = Base.invokelatest(Main.FusedCapture.transpose_driver, ex)
            return Expr(:block, original, Expr(:function, extra.args[1], transposed_calls(extra.args[2])))
        end
        return original
    end
    if FUSED && origin == "route.jl"
        patched = Base.invokelatest(Main.FusedCapture.route_method, ex, name)
        !isnothing(patched) && return patched
    end
    if name === :_sr_saved_finish!
        return history(ex; sparse=false)
    end
    if origin == "route.jl"
        name === :finish! && return history(ex; sparse=true)
        name === :upper! && return sparse_upper(ex)
        name === :lower! && return Expr(:function, ex.args[1], clock(ex.args[2], :lower))
    end
    if name in (:_backend_transpose_solve!, :_sr_saved_lower_transpose!, :_sr_prepared_lower!)
        return Expr(:function, ex.args[1], clock(ex.args[2], :lower))
    end
    if name in (:_sr_saved_unit_upper!, :_upper_transpose_solve!, :_stable_upper_transpose_solve!)
        return Expr(:function, ex.args[1], clock(ex.args[2], :upper_native))
    end
    ex
end

eval_definition(mod, ex, origin) = Core.eval(mod, observe(ex, origin))

const MAPPED_EVAL = Set(("joint.jl", "transform.jl", "unbox.jl", "spike.jl",
                        "btran-exact.jl", "route.jl", "adaptive.jl", "install-layout.jl"))
function map_source(ex, source_path)
    ex isa Expr || return ex
    file = basename(source_path)
    if is_call(ex, :include) && length(ex.args) == 2
        included = ex.args[2]
        included isa String && return :(Main.BtranStages.load($(joinpath(dirname(source_path), included))))
        included in (:ROUTE_PATH, :LOWER_PROOF_FILE) && return :(Main.BtranStages.load($included))
    end
    if is_call(ex, :(Base.include)) && file == "worker.jl"
        @assert length(ex.args) == 3 && ex.args[2] === :Main
        return :(Main.BtranStages.load($(ex.args[3])))
    end
    if is_call(ex, :(Base.include_string)) && file == "load.jl"
        @assert length(ex.args) == 4 && ex.args[2] === :Main
        return :(Main.BtranStages.load_string($(ex.args[3]), $(ex.args[4])))
    end
    if is_call(ex, :(Core.eval)) && file in MAPPED_EVAL
        return :(Main.BtranStages.eval_definition($(ex.args[2]), $(ex.args[3]), $file))
    end
    if ex.head === :macrocall && ex.args[1] === Symbol("@eval") && file in MAPPED_EVAL
        length(ex.args) == 4 && return Expr(:macrocall, ex.args[1:3]..., observe(ex.args[4], file))
        return ex
    end
    name = method_name(ex)
    if file == "route.jl" && name in (:upper!, :lower!, :finish!)
        return observe(ex, file)
    end
    if file == "worker.jl" && name === :main
        ex = deepcopy(ex)
        stmts = ex.args[2].args
        pos = only(findall(x -> x isa Expr && x.head === :(=) && x.args[1] === :t, stmts))
        insert!(stmts, pos, :(Main.BtranStages.reset!()))
        pos = findlast(x -> is_call(x, :persist) && x.args[2] === :OUTPUT, stmts)
        @assert !isnothing(pos)
        insert!(stmts, pos, :(d["btran_stages"] = Main.BtranStages.report()))
        return ex
    end
    if file == "worker.jl" && ex.head === :try && occursin("invokelatest(main)", string(ex.args[1]))
        return Expr(:block, :(Base.invokelatest(Main.BtranStages.install!)), ex)
    end
    Expr(ex.head, (map_source(a, source_path) for a in ex.args)...)
end

load(path) = Base.include(ex -> map_source(ex, path), Main, path)
load_string(src, path) = Base.include_string(ex -> map_source(ex, path), Main, src, path)

function install!()
    js = Main.JS
    specs = (("triangular_factorization", (:transpose_solve!, :_upper_transpose_solve!)),
             ("triangular_indices", (:_stable_upper_transpose_solve!,)),
             ("triangular_rows", (:_finish_triangular_transpose!,)))
    for (file, names) in specs
        path = joinpath(dirname(pathof(js)), file * ".jl")
        for ex in Meta.parseall(read(path, String)).args
            method_name(ex) in names || continue
            if method_name(ex) === :_finish_triangular_transpose!
                instrumented = history(ex; sparse=false)
                Core.eval(js, instrumented)
                # ChainFT installs the same source body with just this signature replacement.
                instrumented = Expr(:function, Main.ChainFT.replace_types(ex.args[1]), instrumented.args[2])
                Core.eval(js, instrumented)
            else
                Core.eval(js, observe(ex, file))
            end
        end
    end
    ex = Main.ReuseSlim.definition(joinpath(Main.KERNEL_DIR, "direct.jl"), "_backend_transpose_solve!")
    Core.eval(js, observe(ex, "direct.jl"))
    if FUSED
        Base.invokelatest(Main.FusedCapture.verify_install!)
    end
    @assert all(haskey(HOOKS, string(label)) for label in LABELS if label !== :fused_capture)
end

end

BtranStages.load(joinpath(@__DIR__, "../ft-pair-layout-integrated/reproduce/worker.jl"))
