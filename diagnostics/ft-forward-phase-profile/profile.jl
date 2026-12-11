module ForwardProfile

const ACTIVE = Ref(false)
const LIMIT = parse(Int, get(ENV, "FT_FORWARD_PROFILE_LIMIT", "0"))
const PHASES = (
    "single_total", "single_spike_begin", "single_lower_checks", "single_input",
    "single_lower", "single_backend_lower_fallback", "single_history_sync", "single_history",
    "single_upper_input", "single_spike_save", "single_upper_index", "single_upper",
    "single_output", "single_spike_finish", "single_logical_upper",
    "pair_total", "pair_buffers", "pair_spike_begin", "pair_input", "pair_lower_checks",
    "pair_lower", "pair_history_sync", "pair_history", "pair_upper_input", "pair_spike_save",
    "pair_upper_index", "pair_upper", "pair_output", "pair_spike_finish",
    "pair_fallback",
)
const STATS = zeros(Int64, 3, length(PHASES))

@inline function record!(id, start, work)
    if ACTIVE[]
        elapsed = Int64(time_ns()-start)
        @inbounds begin
            STATS[1,id] += 1
            STATS[2,id] += elapsed
            STATS[3,id] += work
        end
    end
    return nothing
end

const SELF = @__MODULE__
phase(name) = only(findall(==(name), PHASES))
function recorder(name, t, work)
    return :($SELF.record!($(phase(name)), $t, $work))
end

statements(ex) = ex.args[end].args
assignment(ex, name) = Meta.isexpr(ex, :(=)) && ex.args[1] === name
loop(ex, name) = Meta.isexpr(ex, :for) && ex.args[1].args[1] === name
call(ex, fn) = Meta.isexpr(ex, :call) && ex.args[1] == fn
function time_statement!(body, match, name, work=0)
    i = only(findall(match, body))
    t = gensym(:profile_start)
    old = body[i]
    body[i] = quote
        local $t = time_ns()
        $old
        $(recorder(name,t,work))
    end
    return nothing
end
time_statement!(body, old::Expr, name, work=0) = time_statement!(body, ==(old), name, work)

function time_return!(body, old, name, work=0)
    i = only(findall(==(old), body))
    @assert Meta.isexpr(old, :return)
    t = gensym(:profile_start)
    val = gensym(:profile_value)
    body[i] = quote
        local $t = time_ns()
        local $val = $(old.args[1])
        $(recorder(name,t,work))
        return $val
    end
end

function time_total!(body, name, end_value, work=0)
    i = findlast(==(end_value), body)
    @assert i == lastindex(body)
    t = gensym(:total_start)
    pushfirst!(body, :(local $t = time_ns()))
    insert!(body, i+1, recorder(name,t,work))
end

function profile_packed!(ex)
    body = statements(ex)
    early = only(x for x in body if Meta.isexpr(x,:if) &&
        any(y -> Meta.isexpr(y,:return), statements(x)))
    # This return is disjoint from the paired total below.
    time_return!(statements(early), :(return Main.PairFT._packed_reference_kernel!(out,s,f,a,b)),
        "pair_fallback", :(length(out)))
    time_statement!(body, x -> assignment(x,:entry), "pair_spike_begin")
    first = only(findall(x -> assignment(x,:lower_data), body))
    @assert assignment(body[first+2],:upper_data)
    t = gensym(:buffers_start)
    insert!(body, first+3, recorder("pair_buffers",t,0))
    insert!(body, first, :(local $t = time_ns()))
    time_statement!(body, x -> loop(x,:row), "pair_input", :(n))
    time_statement!(body, x -> assignment(x,:lower_ok), "pair_lower_checks")
    time_statement!(body, :(lower!(mode,lower_data,base.lower,sx,sy)), "pair_lower", :(length(base.lower.nzval)-n))
    time_statement!(body, x -> assignment(x,:cache), "pair_history_sync")
    time_statement!(body, :(Main.GroupedHistory.replay_pair!(lower_data, cache, pack, firstlane, secondlane)),
        "pair_history", :(length(cache.operations)))
    branch = only(x for x in body if Meta.isexpr(x,:if) && x.args[1] == :(isnothing(order)))
    upper = statements(branch)
    time_statement!(upper, x -> loop(x,:row), "pair_upper_input", :(n))
    time_statement!(upper, :(JS._save_prepared_spike!(entry,FirstLane(upper_data),order)), "pair_spike_save",
        :(isnothing(entry) ? 0 : n))
    time_statement!(upper, x -> assignment(x,:columns), "pair_upper_index")
    time_statement!(upper, :(upper!(mode,upper_data,f.upper,columns,order,sx,sy)), "pair_upper", :(length(columns)))
    time_statement!(upper, x -> loop(x,:column), "pair_output", :(n))
    time_statement!(body, :(JS._finish_prepared_spike!(entry,out)), "pair_spike_finish", :(isnothing(entry) ? 0 : n))
    time_total!(body, "pair_total", :out, :n)
    return ex
end

function profile_lower!(ex)
    body = statements(ex)
    guard = only(x for x in body if Meta.isexpr(x,:if))
    t = gensym(:checks_start)
    pass = gensym(:checks_result)
    i = only(findall(==(guard),body))
    body[i] = quote
        local $t = time_ns()
        local $pass = $(guard.args[1])
        $(recorder("single_lower_checks",t,0))
        if $pass
            $(guard.args[2])
        end
    end
    time_return!(statements(guard), :(return JS._backend_forward_solve!(out,b,source)),
        "single_backend_lower_fallback", :(length(out)))
    time_statement!(body, x -> loop(x,:row), "single_input", :(length(out)))
    time_statement!(body, x -> call(x,:lower!), "single_lower", :(length(b.lower.nzval)-length(out)))
    push!(body, :out)
    return ex
end

function profile_single!(ex)
    sig = ex.args[1]
    @assert Meta.isexpr(sig,:where)
    name = sig.args[1].args[1]
    body = statements(ex)
    if name === :_triangular_forward_solve!
        time_statement!(body, x -> assignment(x,:entry), "single_spike_begin")
        time_statement!(body, :(_finish_prepared_spike!(prepared,destination)),
            "single_spike_finish", :(isnothing(prepared) ? 0 : n))
        time_total!(body, "single_total", :(return destination), :n)
    else
        error("Unexpected single FTRAN definition $name")
    end
    return ex
end

function profile_finish!(ex)
    @assert ex.args[1].args[1] === :_finish_triangular_forward!
    body = statements(ex)
    time_statement!(body, x -> assignment(x,:cache), "single_history_sync")
    history = only(x for x in body if Meta.isexpr(x,:if) &&
        x.args[1] == :(operation === Val(:add) && destination isa Vector{Float64}))
    time_statement!(body, ==(history), "single_history", :(length(cache.operations)))
    branch = only(x for x in body if Meta.isexpr(x,:if) && x.args[1] == :(isnothing(order)))
    logical = branch.args[2].args
    for (fn,label) in ((:_save_prepared_spike!, "single_spike_save"), (:_upper_backsolve!, "single_logical_upper"))
        time_statement!(logical, x -> call(x,fn), label, fn === :_save_prepared_spike! ? :(isnothing(prepared) ? 0 : n) : :(n))
    end
    physical = statements(branch)
    for sub in (logical, physical)
        time_statement!(sub, x -> loop(x,:row), "single_upper_input", :n)
        time_statement!(sub, x -> loop(x,:column), "single_output", :n)
    end
    time_statement!(physical, :(_save_prepared_spike!(prepared,factor.work,order)), "single_spike_save",
        :(isnothing(prepared) ? 0 : n))
    time_statement!(physical, x -> assignment(x,:af_columns), "single_upper_index")
    time_statement!(physical, x -> call(x,:(Main.AdaptiveFtran.upper!)), "single_upper", :(length(af_columns)))
    return ex
end

function install!()
    repose = joinpath(pwd(), "diagnostics/ft-ftran-history-integrated/reproduce")
    adaptive = Meta.parseall(read(joinpath(repose,"adaptive.jl"),String)).args
    mod = only(x for x in adaptive if Meta.isexpr(x,:module) && x.args[2] === :AdaptiveFtran)
    lower = only(x for x in statements(mod) if Meta.isexpr(x,:function) &&
        x.args[1] == :(lower_forward!(out,f,source)))
    Core.eval(Main.AdaptiveFtran,profile_lower!(lower))
    # Reuse the pinned source transforms for single FTRAN. Insert timers in
    # their evaluated definitions without replacing the saved fallback bodies.
    load = only(x for x in adaptive if Meta.isexpr(x,:function) && x.args[1] == :(install_adaptive!()))
    body = statements(load)
    eval_sites = findall(==(:(Core.eval(JS,Meta.parse(s)))),body)
    @assert length(eval_sites) == 2
    body[eval_sites[1]] = :(Core.eval(JS,Main.ForwardProfile.profile_single!(Meta.parse(s))))
    body[eval_sites[2]] = :(Core.eval(JS,Main.ForwardProfile.profile_finish!(Meta.parse(s))))
    @assert last(body) == :(Core.eval(PairFT,Meta.parse(s)))
    pop!(body)  # Keep the installed interleaved dispatcher.
    load.args[1] = :(install_forward_profile!())
    Core.eval(Main,load)
    Base.invokelatest(() -> Main.install_forward_profile!())
    packed = only(x for x in Meta.parseall(read(joinpath(repose,"paired.jl"),String)).args if Meta.isexpr(x,:module))
    kernel = only(x for x in statements(packed) if Meta.isexpr(x,:function) &&
        x.args[1] == :(kernel!(mode,out,s,f,a,b,scratch)))
    Core.eval(Main.PackedPair,profile_packed!(kernel))
    return nothing
end

function report()
    return Dict("fields"=>["calls","elapsed_ns","work_proxy"],
                "phases"=>Dict(name=>STATS[:,id] for (id,name) in enumerate(PHASES)))
end

function worker(ex)
    if Meta.isexpr(ex,:function) && ex.args[1]==:(main())
        if LIMIT > 0
            edit=Main.SparseElimination.replace_checked
            ex=edit(ex,:(options(typemax(Int))),:(options(Main.ForwardProfile.LIMIT)),3)
            ex=edit(ex,:(r.status == JS.OPTIMAL && d["original_primal_feasible"]),
                :(r.status == JS.ITERATION_LIMIT && r.statistics.iterations == Main.ForwardProfile.LIMIT))
            ex=edit(ex,:(cert[2] > 0 && cert[3] == 1 && ModeFailures[] == 0 &&
                         FactoryCounts[1] > 0 && !isnothing(LastType[])),
                :(ModeFailures[] == 0 && FactoryCounts[1] > 0 && !isnothing(LastType[])))
        end
        body=statements(ex)
        i=only(findall(==(:(fill!(FactoryCounts, 0))),body))
        insert!(body,i,:(Main.ForwardProfile.ACTIVE[]=true))
        i=findlast(==(:(persist(OUTPUT, d))),body)
        insert!(body,i,:(d["forward_profile"]=Main.ForwardProfile.report()))
    elseif Meta.isexpr(ex,:try) && occursin("invokelatest(main)",string(ex.args[1]))
        body=ex.args[1].args
        i=only(findall(==(:(Main.FreshUpper.install!())),body))
        insert!(body,i+1,:(Main.ForwardProfile.install!()))
    end
    return ex
end

function mapper(ex)
    Meta.isexpr(ex,:module) && ex.args[2]===:UpperRefreshBuffer || return ex
    worker=only(x for x in statements(ex) if Meta.isexpr(x,:function) && x.args[1]==:(worker(ex)))
    pushfirst!(statements(worker),:(ex = Main.ForwardProfile.worker(ex)))
    return ex
end
end

suite=joinpath(pwd(),"diagnostics/ft-upper-refresh-buffer-integrated/reproduce")
Base.include(ForwardProfile.mapper,Main,joinpath(suite,"upper-buffer.jl"))
Base.include(UpperRefreshBuffer.entry,Main,joinpath(UpperRefreshBuffer.PREVIOUS,"medium-worker.jl"))
