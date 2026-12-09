include("../ft-night-screen/probes.jl")

module FtranClock
const TIMED = get(ENV, "FT_FTRAN_TIMED", "0") == "1"
const NS = zeros(UInt64, 2)
const CALLS = zeros(Int, 2)
const ACTIVE = Ref(false)
const SOURCES = Set{String}()

# Only outermost calls count. The generic AbstractVector entry point can
# delegate to the strided entry point after copying its input.
@inline function enter()
    ACTIVE[] && return nothing
    ACTIVE[] = true
    time_ns()
end
@inline function leave(started::UInt64, kind)
    elapsed = time_ns() - started
    @inbounds NS[kind] += elapsed
    @inbounds CALLS[kind] += 1
    ACTIVE[] = false
    nothing
end
@inline leave(::Nothing, kind) = nothing

function wrap(ex, kind, tag)
    body = ex.args[2]
    started = gensym(:ftran_started)
    timed = Expr(:block, :(local $started = Main.FtranClock.enter()),
        Expr(:try, body, false, false, :(Main.FtranClock.leave($started, $kind))))
    @assert isequal(timed.args[2].args[1], body)
    push!(SOURCES,tag)
    Expr(:function, ex.args[1], timed)
end

function eval_adaptive(mod, ex)
    if TIMED && Main.NightProbes.name(ex) === :_triangular_forward_solve!
        ex = wrap(ex, 1, "single-adaptive")
    end
    Main.NightProbes.eval_forward(mod, ex)
end

function install_generic!(js)
    file = joinpath(dirname(pathof(js)), "triangular_factorization.jl")
    defs = [x for x in Meta.parseall(read(file, String)).args
            if Main.NightProbes.name(x) === :_triangular_forward_solve!]
    @assert length(defs) == 2
    for (i, ex) in enumerate(defs)
        Core.eval(js, wrap(ex, 1, "single-generic-$i"))
    end
    nothing
end

function reset!()
    @assert !ACTIVE[]
    fill!(NS,0)
    fill!(CALLS,0)
    nothing
end

function report()
    @assert !ACTIVE[]
    Dict("enabled"=>TIMED,"hooks"=>sort!(collect(SOURCES)),
         "single_ns"=>NS[1],"paired_ns"=>NS[2],"single_calls"=>CALLS[1],"paired_calls"=>CALLS[2])
end

function configure_main(ex)
    body = ex.args[2].args
    input = only(findall(x->x isa Expr && x.head === :(=) && x.args[1] === :input,body))
    parse_problem = only(findall(x->x == :(problem = JS.read_mps(input)),body))
    body[input] = :(input = ENV["FT_FTRAN_MODEL_PATH"])
    body[parse_problem] = :(problem = JS.read_mps(input; format=Symbol(ENV["FT_FTRAN_MODEL_FORMAT"])))
    timed = only(findall(x->x isa Expr && x.head === :(=) && x.args[1] === :t,body))
    insert!(body,timed,:(Main.FtranClock.reset!()))
    saved = findlast(x->x == :(persist(OUTPUT,d)),body)
    @assert !isnothing(saved)
    insert!(body,saved,quote
        d["ftran_clock"] = Main.FtranClock.report()
        d["experiment_arm"] = Main.NightProbes.ARM
        d["experiment_patches"] = sort!(string.(collect(Main.NightProbes.CHECKS)))
        d["input_shape"] = Dict("rows"=>size(problem.A,1),"columns"=>size(problem.A,2),
                                "nonzeros"=>SparseArrays.nnz(problem.A))
    end)
    ex
end

function map_file(ex,file)
    ex isa Expr || return ex
    filename = basename(file)
    name = Main.NightProbes.name(ex)
    if filename == "worker.jl" && name === :main
        return configure_main(ex)
    elseif filename == "worker.jl" && ex.head === :try && occursin("invokelatest(main)",string(ex.args[1]))
        return TIMED ? Expr(:block, :(Main.FtranClock.install_generic!(JS)), ex) : ex
    elseif ex.head === :call && ex.args[1] === :include && length(ex.args) == 2
        target = ex.args[2]
        if target in ("select-proof.jl", "install-layout.jl", "paired.jl")
            return :(Main.FtranClock.load($(joinpath(dirname(file), target))))
        elseif target === :LOWER_PROOF_FILE
            return :(Main.FtranClock.load(LOWER_PROOF_FILE))
        end
    elseif filename == "adaptive.jl" && ex == :(Core.eval(JS,Meta.parse(s)))
        return :(Main.FtranClock.eval_adaptive(JS,Meta.parse(s)))
    elseif TIMED && filename == "install-layout.jl" && ex.head === :macrocall &&
               ex.args[1] === Symbol("@eval") && length(ex.args) == 4 &&
               Main.NightProbes.name(ex.args[4]) === :kernel!
        @assert ex.args[3] === :PairFT
        return Expr(:macrocall,ex.args[1:3]...,wrap(ex.args[4],2,"paired-layout"))
    elseif filename == "paired.jl" && name === :kernel! && Main.NightProbes.PAIRED
        return Main.NightProbes.map_file(ex,file)
    end
    Expr(ex.head,map(a->map_file(a,file),ex.args)...)
end

load(file) = Base.include(ex->map_file(ex,file), Main, file)
end

FtranClock.load(ENV["FT_FTRAN_WORKER"])
