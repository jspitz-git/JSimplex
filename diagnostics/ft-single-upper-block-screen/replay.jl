include(joinpath(pwd(),"diagnostics/ft-forward-reuse8-profile/pivots.jl"))
module SingleReplay
using Random
include("kernel.jl")
const ACTIVE=Ref(false)
const LIMIT=parse(Int,ENV["FT_FORWARD_PROFILE_LIMIT"])
const CALL=Ref(0)
const N=45131
const MASK=let rng=Xoshiro(240), m=falses(N)
    for i in 1:64:N
        m[rand(rng,i:min(i+63,N))]=true
    end
    m
end
const SAMPLE=Ref(0)
const NS=Ref(0)
const LAST=Ref((0,false))
const PATH=ARGS[end-1]*".samples.tsv"
const CAPTURE=Ref(false)
const INPUT=Float64[]
const HITS=Ref(0)
const MISSES=zeros(Int,6)
const COLUMNS=Ref(0)
const SAME=Ref(0)
const ALLOC=fill(-1,ARMS)
const SPANS=Ref(0)
const DIRECT=Ref(0)
const SPAN_USE=Ref(false)
const RNG=Xoshiro(701)
function schedule()
    a=randperm(RNG,ARMS).-1
    b=randperm(RNG,ARMS).-1
    return [a;reverse(a);b;reverse(b)]
end
same(x,y)=reinterpret(UInt64,x)==reinterpret(UInt64,y)
function start!()
    open(PATH,"w") do io
        println(io,"sample\tcall\tpivot\tn\tage\tprepare\tdirty\tprefix\tsparse\tspans\ttail\tnonzero\tterms\tdirect\tposition\tcandidate\tupper_output_ns\tforward_ns")
    end
    ACTIVE[]=true
    Main.PhaseFT.reset!()
end
@inline function pick!()
    ACTIVE[] || return false
    i=(CALL[]+=1)
    LIMIT>0 || MASK[i]
end
function census!(out,f,cols,order,sparse)
    ACTIVE[] || return
    p=ready_prefix(f,cols,order,f.work)
    SPAN_USE[]=p>0 && available(f,order)
    SPANS[]+=SPAN_USE[]
    HITS[]+=p>0
    COLUMNS[]+=p
    LAST[]=(p,sparse)
    if p==0
        DIRECT[]+=direct_ok(out,f.work,f,cols,order)
        c=Main.PairedSingletonCache.CACHE
        reason = !c.valid ? 1 : c.age!=length(f.updates) ? 2 : c.factor.value!==f ? 3 :
                 c.upper.value!==f.upper ? 4 : c.order.value!==order ? 5 : 6
        MISSES[reason]+=1
    end
end
function stamp(f)
    c=f.row_cache
    k=Main.PairedSingletonCache.CACHE
    (length(f.updates),c.update_count,length(c.operations),length(c.active_upper),
     c.upper_dirty,c.upper_prefix_safe,k.valid,k.age,k.pending,Main.PairedUpperFusion.PREFIX[])
end
@inline function run!(mode,dest,f,rhs,prep)
    t=time_ns()
    Main.JS._replay_single!(dest,f,rhs,prep,mode)
    Int(time_ns()-t)
end
function timed!(arm,dest,f,rhs,prep)
    Base.Cartesian.@nif 9 j -> (arm==j-1) j -> run!(Val(j-1),dest,f,rhs,prep)
end
function replay!(out,f,rhs,prep,before,dirty)
    i=(SAMPLE[]+=1)
    call=CALL[]
    pivot=length(Main.PhaseFT.TRACE)
    n=length(out)
    p,sparse=LAST[]
    state=stamp(f)
    @assert state[1]==state[2] && !state[5]
    cache=f.row_cache.prepared
    @assert !isnothing(cache)
    next=cache.next
    slot=cache.entries[3-next]
    @assert slot.destination===(prep ? out : nothing)
    bindings=map(x->x.destination,cache.entries)
    expected=copy(out)
    work=copy(f.work)
    spike=prep ? copy(slot.spike) : Float64[]
    direction=prep ? copy(slot.direction) : Float64[]
    @assert !Base.mightalias(out,f.work)
    @assert out===rhs || (!Base.mightalias(out,rhs) && !Base.mightalias(f.work,rhs) && same(before,rhs))
    # Independently verify the permutation and every fused column outside timings.
    @assert isperm(f.column_order)
    order=Main.JS._upper_order(f.upper)
    if p>0
        diag=Main.PairedSingletonCache.CACHE.diagonal
        for j in 1:p
            id=order.order[j]
            @assert f.row_cache.active_upper[j]==j && order.positions[id]==j
            d=Main.PairedSingletonCache.singleton(f.upper[j],id,order)
            @assert !iszero(d) && isfinite(d) && d===diag[id]
        end
    end
    spans=SPAN_USE[]
    if spans
        @assert Main.SpanOutput.matches(Main.SpanOutput.META.spans,order.order,f.column_order)
    end
    cols=f.row_cache.active_upper
    ntail=length(cols)-p
    nonzero=terms=0
    for slot in p+1:length(cols)
        j=cols[slot]
        if !sparse || !iszero(work[order.order[j]])
            nonzero+=1
            terms+=length(f.upper[j].values)-1
        end
    end
    series=schedule()
    rows=NTuple{4,Int}[]
    sizehint!(rows,length(series))
    old=GC.enable(false)
    try
        for k in (1-ARMS):length(series)+1
            arm=k<1 ? k+ARMS-1 : k>length(series) ? 0 : series[k]
            cache.next=3-next
            out===rhs && copyto!(out,before)
            CAPTURE[]=k<=0
            NS[]=0
            elapsed=timed!(arm,out,f,rhs,prep)
            u=NS[]
            @assert 0<u<elapsed
            @assert same(out,expected) && same(f.work,work) && stamp(f)==state
            @assert out===rhs || same(rhs,before)
            @assert cache.next==next && all(j->cache.entries[j].destination===bindings[j],1:2)
            @assert !prep || (same(slot.spike,spike) && same(slot.direction,direction))
            SAME[]+=1
            if 1<=k<=length(series)
                push!(rows,(k,arm,u,elapsed))
            end
        end
    finally
        GC.enable(old)
    end
    open(PATH,"a") do io
        for row in rows
            println(io,join((i,call,pivot,n,state[1],Int(prep),Int(dirty),p,Int(sparse),Int(spans),ntail,nonzero,terms,Int(p==0 && direct_ok(out,f.work,f,cols,order)),row...),'\t'))
        end
    end
    if i==1 || i%50==0
        println("Replay ",i," call=",call," pivot=",pivot," prefix=",p," hits=",HITS[]," spans=",SPANS[])
        flush(stdout)
    end
    nothing
end
function before_upper!(f,cols,order,sparse,mode::Val{M}) where M
    p=ready_prefix(f,cols,order,f.work)
    @assert (p,sparse)==LAST[] && (p>0 && available(f,order))==SPAN_USE[]
    if M==0
        copyto!(resize!(INPUT,length(f.work)),f.work)
    else
        @assert same(INPUT,f.work)
    end
    if p>0 && ALLOC[M+1]<0
        out=similar(INPUT)
        for k in 1:2
            if M==0
                ALLOC[M+1]=@allocated Main.SingleTailIntegration.solve!(out,f.work,f,cols,order,sparse)
            else
                ALLOC[M+1]=@allocated candidate!(out,f.work,f,cols,order,sparse,mode)
            end
            copyto!(f.work,INPUT)
        end
    end
end
function single!(ex)
    replay=deepcopy(ex)
    sig=replay.args[1].args[1]
    sig.args[1]=:_replay_single!
    push!(sig.args,:replay_arm)
    edit=Main.SparseElimination.replace_checked
    replay=edit(replay,:(_finish_triangular_forward!(destination,factor,prepared,n)),
        :(_replay_finish!(destination,factor,prepared,n,replay_arm)))
    Core.eval(Main.JS,replay)
    body=ex.args[end].args
    @assert last(body)==:(return destination)
    pushfirst!(body,quote
        local replay_pick=Main.SingleReplay.pick!()
        local replay_gc=replay_pick ? GC.enable(false) : false
        local replay_before=replay_pick ? copy(rhs) : nothing
        local replay_dirty=factor.row_cache.upper_dirty
    end)
    insert!(body,length(body),quote
        if replay_pick
            try
                Main.SingleReplay.replay!(destination,factor,rhs,prepare_update,replay_before,replay_dirty)
            finally
                GC.enable(replay_gc)
            end
        end
    end)
    ex
end
function finish!(ex)
    replay=deepcopy(ex)
    replay.args[1].args[1]=:_replay_finish!
    push!(replay.args[1].args,:replay_arm)
    edit=Main.SparseElimination.replace_checked
    orig=:(Main.SingleTailIntegration.solve!(destination,factor.work,factor,af_columns,order,af_safe))
    replay=edit(replay,orig,quote
        Main.SingleReplay.CAPTURE[] && Main.SingleReplay.before_upper!(factor,af_columns,order,af_safe,replay_arm)
        local replay_start=time_ns()
        if replay_arm===Val(0)
            $orig
        else
            Main.SingleReplay.candidate!(destination,factor.work,factor,af_columns,order,af_safe,replay_arm)
        end
        Main.SingleReplay.NS[]=Int(time_ns()-replay_start)
    end)
    Core.eval(Main.JS,replay)
    edit(ex,orig,quote
        Main.SingleReplay.census!(destination,factor,af_columns,order,af_safe)
        $orig
    end)
end
function report()
    @assert CALL[]==(LIMIT>0 ? 41 : N)
    @assert HITS[]+sum(MISSES)==CALL[] && HITS[]>CALL[]*0.7
    @assert 0<COLUMNS[]<=343462*HITS[]
    @assert SAME[]==(5*ARMS+1)*SAMPLE[] && SAMPLE[]==(LIMIT>0 ? 41 : count(MASK))
    Dict("misses"=>MISSES,"calls"=>CALL[],"eligible"=>HITS[],"prefix_columns"=>COLUMNS[],"samples"=>SAMPLE[],
         "checked"=>SAME[],"bytes"=>ALLOC,"arms"=>collect(NAMES),"spans"=>SPANS[],"direct"=>DIRECT[])
end
statements(ex)=ex.args[end].args
call(ex,fn)=Meta.isexpr(ex,:call) && ex.args[1]==fn
function install!()
    repose = joinpath(pwd(), "diagnostics/ft-ftran-history-integrated/reproduce")
    adaptive = Meta.parseall(read(joinpath(repose,"adaptive.jl"),String)).args
    # Reuse the pinned source transforms for single FTRAN. Insert timers in
    # their evaluated definitions without replacing the saved fallback bodies.
    load = only(x for x in adaptive if Meta.isexpr(x,:function) && x.args[1] == :(install_adaptive!()))
    body = statements(load)
    eval_sites = findall(==(:(Core.eval(JS,Meta.parse(s)))),body)
    @assert length(eval_sites) == 2
    body[eval_sites[1]] = :(Core.eval(JS,Main.SingleReplay.single!(Meta.parse(s))))
    body[eval_sites[2]] = :(Core.eval(JS,Main.SingleReplay.finish!(Main.SingleTailIntegration.patch(Meta.parse(s),false))))
    @assert last(body) == :(Core.eval(PairFT,Meta.parse(s)))
    # Do not recreate any of the installed backup methods or the paired dispatcher.
    resize!(body,eval_sites[2])
    filter!(x -> !call(x,:af_save),body)
    load.args[1] = :(install_forward_profile!())
    Core.eval(Main,load)
    Base.invokelatest(() -> Main.install_forward_profile!())
    @assert Main.SingleTailIntegration.INSTALLED[] && Main.LOWER_PROOF_VERSION=="arrays"
    Main.PhaseFT.install!()
    return nothing
end

function worker(ex)
    if Meta.isexpr(ex,:function) && ex.args[1]==:(main())
        if LIMIT > 0
            edit=Main.SparseElimination.replace_checked
            ex=edit(ex,:(options(typemax(Int))),:(options(Main.SingleReplay.LIMIT)),3)
            ex=edit(ex,:(r.status == JS.OPTIMAL && d["original_primal_feasible"]),
                :(r.status == JS.ITERATION_LIMIT && r.statistics.iterations == Main.SingleReplay.LIMIT))
            ex=edit(ex,:(cert[2] > 0 && cert[3] == 1 && ModeFailures[] == 0 &&
                         FactoryCounts[1] > 0 && !isnothing(LastType[])),
                :(ModeFailures[] == 0 && FactoryCounts[1] > 0 && !isnothing(LastType[])))
        end
        body=statements(ex)
        i=only(findall(==(:(fill!(FactoryCounts, 0))),body))
        insert!(body,i,:(begin Main.SingleReplay.start!() end))
        i=findlast(==(:(persist(OUTPUT, d))),body)
        insert!(body,i,:(begin d["single_replay"]=Main.SingleReplay.report();d["pivots"]=Main.PhaseFT.report() end))
    elseif Meta.isexpr(ex,:try) && occursin("invokelatest(main)",string(ex.args[1]))
        body=ex.args[1].args
        i=only(findall(==(:(Main.SingleTailIntegration.install!())),body))
        insert!(body,i+1,:(Main.SingleReplay.install!()))
    end
    return ex
end

function loader(ex)
    Meta.isexpr(ex,:module) && ex.args[2] === :SingleTailIntegration || return ex
    method(sig)=only(x for x in ex.args[end].args if Meta.isexpr(x,:function) && x.args[1]==sig).args[end].args
    body=method(:(worker(ex)))
    @assert last(body)===:ex
    body[end]=:(return Main.SingleReplay.worker(ex))
    return ex
end
end
Base.include(SingleReplay.loader,Main,joinpath(pwd(),"diagnostics/ft-single-upper-tail-integrated/reproduce/loader.jl"))
Base.include(SingleTailIntegration.entry,Main,joinpath(SwapBoundaryIntegration.PREVIOUS,"medium-worker.jl"))
