include("pivots.jl")
module ForwardProfile

const ACTIVE = Ref(false)
const LIMIT = parse(Int, get(ENV, "FT_FORWARD_PROFILE_LIMIT", "0"))
const PHASES = (
    "single_total", "single_spike_begin", "single_lower_checks", "single_input",
    "single_lower", "single_backend_lower_fallback", "single_history_sync", "single_history",
    "single_upper_input", "single_spike_save", "single_upper_index", "single_upper",
    "single_output", "single_spike_finish", "single_logical_upper",
    "pair_total", "pair_buffers", "pair_spike_begin", "pair_input", "pair_lower_checks",
    "pair_lower", "pair_history_sync", "pair_history", "pair_upper_input", "pair_diagonals", "pair_span_maintenance", "pair_prefix",
    "pair_upper_index", "pair_upper", "pair_output", "pair_spike_finish",
    "pair_fallback",
)
const STATS = zeros(Int64, 3, length(PHASES))

# The solver uses one thread. Keep disjoint totals by dimension and
# requested spike preparation, without scanning or retaining factor data.
const GROUP=Ref(1)
const GROUP_STATS=zeros(Int64,3,15,6)
const GROUP_META=zeros(Int64,6,6)
const GROUP_NAMES=("reduced_aux","reduced_prepare","original_aux","original_prepare","other_aux","other_prepare")
@inline function group!(n,prepare)
    GROUP[]=(n==343462 ? 1 : n==586972 ? 3 : 5)+Int(prepare)
    nothing
end
@inline function group_record!(id,ns,work)
    g=GROUP[]
    @inbounds begin
        GROUP_STATS[1,id,g]+=1
        GROUP_STATS[2,id,g]+=ns
        GROUP_STATS[3,id,g]+=work
    end
    nothing
end
@inline function record!(id, start, work)
    if ACTIVE[]
        elapsed = Int64(time_ns()-start)
        @inbounds begin
            STATS[1,id] += 1
            STATS[2,id] += elapsed
            STATS[3,id] += work
            id<=15 && group_record!(id,elapsed,work)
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

# Only observe the diagonal cache. Do not prepare it on single FTRAN.
@inline function cache_prefix(f,columns,order)
    K=Main.PairedSingletonCache
    c=K.CACHE
    rows=f.row_cache
    if rows.upper_prefix_safe && !rows.upper_dirty && columns===rows.active_upper &&
       length(columns)==length(order.order)==length(f.upper)==length(c.diagonal) &&
       K.owns(c,f,order) && c.valid && c.age==length(f.updates)
        return Main.PairedUpperFusion.PREFIX[]
    end
    -1
end

const COUNTS=zeros(Int,12)
const NAMES=("pair_reused","pair_fused","pair_upper_dirty","pair_sparse_x","pair_sparse_y",
             "pair_cache_hits","pair_using_spans","single_upper_dirty","single_sparse",
             "single_cache_hits","single_cached_prefix_columns","single_cache_positive")
const HIT_NS=Ref(Int64(0))
@inline function single_meta!(dirty,sparse,prefix)
    if ACTIVE[]
        g=GROUP[]
        GROUP_META[1,g]+=dirty
        GROUP_META[2,g]+=sparse
        GROUP_META[3,g]+=prefix>=0
        GROUP_META[4,g]+=max(prefix,0)
        GROUP_META[5,g]+=prefix>0
        COUNTS[8]+=dirty
        COUNTS[9]+=sparse
        if prefix>=0
            COUNTS[10]+=1
            COUNTS[11]+=prefix
            COUNTS[12]+=prefix>0
        end
    end
end
@inline function pair_meta!(reused,fused,dirty,sx,sy,hit)
    if ACTIVE[]
        COUNTS[1]+=reused
        COUNTS[2]+=fused
        COUNTS[3]+=dirty
        COUNTS[4]+=sx
        COUNTS[5]+=sy
        COUNTS[6]+=hit
        COUNTS[7]+=Main.SpanController.WINDOW.enabled
    end
end
function profile_packed!(ex)
    body=statements(ex)
    early=only(x for x in body if Meta.isexpr(x,:if) &&
        any(y -> Meta.isexpr(y,:return), statements(x)))
    time_return!(statements(early), :(return Main.PairFT._packed_reference_kernel!(out,s,f,a,b)),
        "pair_fallback", :(length(out)))
    time_statement!(body, x -> assignment(x,:entry), "pair_spike_begin")
    a=only(findall(x->assignment(x,:lower_data),body))
    b=only(findall(x->assignment(x,:upper_data),body))
    @assert b>a
    t=gensym(:buffer_time)
    insert!(body,b+1,recorder("pair_buffers",t,0))
    insert!(body,a,:(local $t=time_ns()))
    time_statement!(body, x->Meta.isexpr(x,:if) && x.args[1]==:(Main.PairedRhs.eligible(mode,lower_data,a,b)), "pair_input", :n)
    time_statement!(body,x->assignment(x,:lower_ok),"pair_lower_checks")
    time_statement!(body, :(Main.PairedLower.solve!(mode,lower_data,base.lower,sx,sy,lower_ok,f)),
        "pair_lower", :(length(base.lower.nzval)-n))
    time_statement!(body,x->assignment(x,:cache),"pair_history_sync")
    time_statement!(body, :(Main.GroupedHistory.replay_pair!(lower_data, cache, pack, firstlane, secondlane)),
        "pair_history", :(length(cache.operations)))
    branch=only(x for x in body if Meta.isexpr(x,:if) && x.args[1]==:(isnothing(order)))
    upper=statements(branch)
    fragment=only(x for x in upper if Meta.isexpr(x,:block) && (:(fused_save=false) in x.args))
    @assert count(x->Meta.isexpr(x,:if) && x.args[1]==:(!fused_save),fragment.args)==1
    time_statement!(upper,==(fragment),"pair_upper_input",:n)
    i=only(findall(x->assignment(x,:columns),upper))
    insert!(upper,i,:(profile_dirty=cache.upper_dirty))
    time_statement!(upper,x->assignment(x,:columns),"pair_upper_index")
    i=only(findall(==(:(Main.PairedUpperFusion.finish!(mode,upper_data,f,columns,order,sx,sy,out,s,A.AUDIT))),upper))
    insert!(upper,i,:(profile_hit=Main.ForwardProfile.cache_prefix(f,columns,order)>=0))
    insert!(upper,i+2,:(Main.ForwardProfile.pair_meta!(upper_data===lower_data,fused_save,profile_dirty,sx,sy,profile_hit)))
    time_statement!(body, :(JS._finish_prepared_spike!(entry,out)), "pair_spike_finish", :(isnothing(entry) ? 0 : n))
    time_total!(body,"pair_total",:out,:n)
    ex
end

# Wrap existing calls and loops after all installed upper transforms.
function instrument_fusion(ex)
    locate(name)=only(x for x in statements(ex) if Meta.isexpr(x,:function) && x.args[1].args[1]===name).args[end].args
    fused=locate(:fused!)
    time_statement!(fused,:(Main.PairedUpperLookahead.tail!(data,mode,upper,columns,order,sx,sy,prefix)),
        "pair_upper",:(length(columns)-prefix))
    block=only(x for x in fused if Meta.isexpr(x,:block) &&
        any(y->Meta.isexpr(y,:if) && y.args[1]==:(Main.SpanController.WINDOW.enabled),x.args))
    time_statement!(fused,==(block),"pair_prefix",:prefix)
    time_return!(fused,:(return emit!(data,destinations,order,result,prefix+1,length(data))),
        "pair_output",:(length(data)-prefix))
    finish=locate(:finish!)
    time_statement!(finish,x->assignment(x,:ready),"pair_diagonals",:(length(columns)))
    branch=only(x for x in finish if Meta.isexpr(x,:if) && x.args[1]==:(prefix>0))
    guards=only(x for x in branch.args[2].args if Meta.isexpr(x,:block) &&
        any(y->Meta.isexpr(y,:&&) && y.args[1]===:use_spans,x.args))
    time_statement!(guards.args,x->Meta.isexpr(x,:&&) && x.args[1]===:use_spans,"pair_span_maintenance")
    alt=statements(branch)
    time_statement!(alt,x->Meta.isexpr(x,:if) && x.args[1]===:ready,"pair_upper",:(length(columns)))
    time_statement!(alt,x->loop(x,:column),"pair_output",:(length(data)))
    ex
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
        pushfirst!(body,:(Main.ForwardProfile.group!(length(destination),prepare_update)))
    else
        error("Unexpected single FTRAN definition $name")
    end
    return ex
end

@inline function upper_end!(t,n,prefix)
    if ACTIVE[]
        ns=Int64(time_ns()-t)
        STATS[1,12]+=1
        STATS[2,12]+=ns
        STATS[3,12]+=n
        group_record!(12,ns,n)
        if prefix>=0
            HIT_NS[]+=ns
            GROUP_META[6,GROUP[]]+=ns
        end
    end
    nothing
end
@assert PHASES[12]=="single_upper"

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
    insert!(physical,only(findall(x->assignment(x,:af_columns),physical)),:(profile_dirty=cache.upper_dirty))
    time_statement!(physical, x -> assignment(x,:af_columns), "single_upper_index")
    i=only(findall(x->call(x,:(Main.AdaptiveFtran.upper!)),physical))
    original=physical[i]
    physical[i]=quote
        local profile_prefix=Main.ForwardProfile.cache_prefix(factor,af_columns,order)
        Main.ForwardProfile.single_meta!(profile_dirty,af_safe,profile_prefix)
        local upper_start=time_ns()
        $original
        Main.ForwardProfile.upper_end!(upper_start,length(af_columns),profile_prefix)
    end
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
    # Do not recreate any of the installed backup methods or the paired dispatcher.
    resize!(body,eval_sites[2])
    filter!(x -> !call(x,:af_save),body)
    load.args[1] = :(install_forward_profile!())
    Core.eval(Main,load)
    Base.invokelatest(() -> Main.install_forward_profile!())
    @assert Main.PairedFusionIntegration.INSTALLED[] && Main.LOWER_PROOF_VERSION=="arrays"
    Main.PhaseFT.install!()
    return nothing
end

function report()
    return Dict("fields"=>["calls","elapsed_ns","work_proxy"],
                "single_groups"=>Dict(k=>Dict("phases"=>Dict(PHASES[j]=>GROUP_STATS[:,j,i] for j in 1:15),
                    "upper_dirty"=>GROUP_META[1,i],"upper_sparse"=>GROUP_META[2,i],
                    "cache_hits"=>GROUP_META[3,i],"cached_prefix_columns"=>GROUP_META[4,i],
                    "positive_prefix"=>GROUP_META[5,i],"hit_ns"=>GROUP_META[6,i])
                    for (i,k) in enumerate(GROUP_NAMES)),
                "counts"=>Dict(k=>COUNTS[i] for (i,k) in enumerate(NAMES)),
                "single_cache_hit_upper_ns"=>HIT_NS[],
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
        insert!(body,i,:(begin Main.ForwardProfile.ACTIVE[]=true; Main.PhaseFT.reset!() end))
        i=findlast(==(:(persist(OUTPUT, d))),body)
        insert!(body,i,:(begin d["forward_profile"]=Main.ForwardProfile.report();d["pivots"]=Main.PhaseFT.report() end))
    elseif Meta.isexpr(ex,:try) && occursin("invokelatest(main)",string(ex.args[1]))
        body=ex.args[1].args
        i=only(findall(==(:(Main.PairedFusionIntegration.install!())),body))
        insert!(body,i+1,:(Main.ForwardProfile.install!()))
    end
    return ex
end

function loader(ex)
    Meta.isexpr(ex,:module) && ex.args[2] === :Reuse8Integration || return ex
    method(sig)=only(x for x in ex.args[end].args if Meta.isexpr(x,:function) && x.args[1]==sig).args[end].args
    fusion=method(:(map_fusion(ex)))
    @assert last(fusion)==:(return ex)
    fusion[end]=:(return Main.ForwardProfile.instrument_fusion(ex))
    patch=method(:(patch(kernel)))
    @assert last(patch)===:kernel
    patch[end]=:(return Main.ForwardProfile.profile_packed!(kernel))
    body=method(:(worker(ex)))
    @assert last(body)==:(return ex)
    body[end]=:(return Main.ForwardProfile.worker(ex))
    return ex
end
end
Base.include(ForwardProfile.loader,Main,joinpath(pwd(),"diagnostics/ft-paired-permutation-reuse8-integrated/reproduce/loader.jl"))
Base.include(Reuse8Integration.entry,Main,joinpath(SwapBoundaryIntegration.PREVIOUS,"medium-worker.jl"))
