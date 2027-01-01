include(joinpath(pwd(),"diagnostics/ft-forward-reuse8-profile/pivots.jl"))
module SingleTimed
const LIMIT=parse(Int,ENV["FT_FORWARD_PROFILE_LIMIT"])
const USE=ENV["FT_SINGLE_SPAN16X4"]=="1"
const KERNEL=joinpath(pwd(),"diagnostics/ft-single-upper-tail-screen/kernel.jl")
const ACTIVE=Ref(false)
const TOTAL=zeros(Int,10,2)
const START=Ref(UInt64(0))
const LOGGED=Ref(0)

# Record the actual prefix chosen, with no second eligibility inspection.
const PREFIX=Ref(0)
const FUSION=joinpath(pwd(),"diagnostics/ft-single-output-fusion-integrated/reproduce/fusion.jl")
const SPAN=Ref(false)
const LATE=Ref(false)
function count_prefix(ex)
    Meta.isexpr(ex,:function) || return ex
    sig=ex.args[1]
    sig=Meta.isexpr(sig,:where) ? sig.args[1] : sig
    sig.args[1] in (:candidate!,:solve!) || return ex
    body=ex.args[end].args
    i=only(findall(==(:(p=ready_prefix(f,cols,order,x))),body))
    insert!(body,i+1,quote
        Main.SingleTimed.PREFIX[]=p
        Main.SingleTimed.SPAN[]=false
        Main.SingleTimed.LATE[]=false
    end)
    guards=filter(x->Meta.isexpr(x,:if),body)
    @assert guards[1].args[1]==:(p==0) && occursin("mightalias",string(guards[2]))
    pushfirst!(guards[2].args[2].args,:(Main.SingleTimed.PREFIX[]=0))
    if sig.args[1]===:candidate!
        spans=only(x for x in guards if x.args[1]==:(M>=6 && available(f,order)))
        pushfirst!(spans.args[2].args,:(Main.SingleTimed.SPAN[]=true))
        restart=only(x for x in spans.args[2].args if Meta.isexpr(x,:if) && x.args[1]==:(todo>0))
        pushfirst!(restart.args[2].args,:(Main.SingleTimed.LATE[]=true))
        body=spans.args[3].args
    end
    loop=only(x for x in body if Meta.isexpr(x,:for))
    bad=only(x for x in loop.args[end].args if Meta.isexpr(x,:if) && x.args[1]==:(iszero(d)||!isfinite(d)))
    pushfirst!(bad.args[2].args,:(Main.SingleTimed.LATE[]=true))
    ex
end
Base.include(count_prefix,@__MODULE__,KERNEL)

function start!()
    Main.PhaseFT.reset!()
    fill!(TOTAL,0)
    START[]=time_ns()
    ACTIVE[]=true
end
const U_NS=Ref(0)
function record!(start,n)
    ns=Int(time_ns()-start)
    ACTIVE[] || return
    p=PREFIX[]
    g=n==343462 ? 1 : 2
    @assert (n==343462 || n==586972) && 0<U_NS[]<=ns && 0<=p<=n
    TOTAL[1,g]+=1
    TOTAL[2,g]+=U_NS[]
    TOTAL[3,g]+=ns
    TOTAL[4,g]+=p>0
    TOTAL[5,g]+=p
    TOTAL[6,g]+=p>0 ? U_NS[] : 0
    TOTAL[7,g]+=p>0 ? ns : 0
    TOTAL[8,g]+=n
    TOTAL[9,g]+=SPAN[]
    TOTAL[10,g]+=LATE[]
    if sum(@view TOTAL[1,:]) >= LOGGED[]+5000
        LOGGED[]+=5000
        println("Single ",LOGGED[]," pivot=",length(Main.PhaseFT.TRACE),
                " U=",sum(@view TOTAL[2,:])/1e9," FTRAN=",sum(@view TOTAL[3,:])/1e9,
                " elapsed=",Float64(time_ns()-START[])/1e9)
        flush(stdout)
    end
end
function single!(ex)
    body=ex.args[end].args
    @assert last(body)==:(return destination)
    pushfirst!(body,:(local single_clock=time_ns()))
    insert!(body,length(body),:(Main.SingleTimed.record!(single_clock,n)))
    ex
end
function finish!(ex)
    ex=Main.SingleOutputIntegration.patch(ex,false)
    orig=:(Main.SingleOutputIntegration.solve!(destination,factor.work,factor,af_columns,order,af_safe))
    chosen=USE ? :(Main.SingleTimed.candidate!(destination,factor.work,factor,af_columns,order,af_safe,Val(8))) : orig
    Main.SparseElimination.replace_checked(ex,orig,quote
        local upper_start=time_ns()
        $chosen
        Main.SingleTimed.U_NS[]=Int(time_ns()-upper_start)
    end)
end
function report()
    names=("calls","upper_output_ns","single_ns","used","columns","used_upper_output_ns","used_single_ns","rows","spans","restarts")
    Dict("candidate"=>USE,"groups"=>Dict(key=>Dict(v=>TOTAL[r,g] for (r,v) in enumerate(names))
        for (g,key) in enumerate(("reduced","original"))))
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
    body[eval_sites[1]] = :(Core.eval(JS,Main.SingleTimed.single!(Meta.parse(s))))
    body[eval_sites[2]] = :(Core.eval(JS,Main.SingleTimed.finish!(Meta.parse(s))))
    @assert last(body) == :(Core.eval(PairFT,Meta.parse(s)))
    # Do not recreate any of the installed backup methods or the paired dispatcher.
    resize!(body,eval_sites[2])
    filter!(x -> !call(x,:af_save),body)
    load.args[1] = :(install_forward_profile!())
    Core.eval(Main,load)
    Base.invokelatest(() -> Main.install_forward_profile!())
    @assert Main.SingleOutputIntegration.INSTALLED[] && Main.LOWER_PROOF_VERSION=="arrays"
    Main.PhaseFT.install!()
    return nothing
end

function worker(ex)
    if Meta.isexpr(ex,:function) && ex.args[1]==:(main())
        if LIMIT > 0
            edit=Main.SparseElimination.replace_checked
            ex=edit(ex,:(options(typemax(Int))),:(options(Main.SingleTimed.LIMIT)),3)
            ex=edit(ex,:(r.status == JS.OPTIMAL && d["original_primal_feasible"]),
                :(r.status == JS.ITERATION_LIMIT && r.statistics.iterations == Main.SingleTimed.LIMIT))
            ex=edit(ex,:(cert[2] > 0 && cert[3] == 1 && ModeFailures[] == 0 &&
                         FactoryCounts[1] > 0 && !isnothing(LastType[])),
                :(ModeFailures[] == 0 && FactoryCounts[1] > 0 && !isnothing(LastType[])))
        end
        body=statements(ex)
        i=only(findall(==(:(fill!(FactoryCounts, 0))),body))
        insert!(body,i,:(begin Main.SingleTimed.start!() end))
        i=findlast(==(:(persist(OUTPUT, d))),body)
        insert!(body,i,:(begin d["single_timed"]=Main.SingleTimed.report();d["pivots"]=Main.PhaseFT.report() end))
    elseif Meta.isexpr(ex,:try) && occursin("invokelatest(main)",string(ex.args[1]))
        body=ex.args[1].args
        i=only(findall(==(:(Main.SingleOutputIntegration.install!())),body))
        insert!(body,i+1,:(Main.SingleTimed.install!()))
    end
    return ex
end

function loader(ex)
    Meta.isexpr(ex,:module) && ex.args[2] === :SingleOutputIntegration || return ex
    method(sig)=only(x for x in ex.args[end].args if Meta.isexpr(x,:function) && x.args[1]==sig).args[end].args
    body=method(:(worker(ex)))
    @assert last(body)===:ex
    defs=ex.args[end].args
    i=only(findall(==(:(include("fusion.jl"))),defs))
    defs[i]=:(Base.include(Main.SingleTimed.count_prefix,@__MODULE__,Main.SingleTimed.FUSION))
    body[end]=:(return Main.SingleTimed.worker(ex))
    return ex
end
end
Base.include(SingleTimed.loader,Main,joinpath(pwd(),"diagnostics/ft-single-output-fusion-integrated/reproduce/loader.jl"))
Base.include(SingleOutputIntegration.entry,Main,joinpath(SwapBoundaryIntegration.PREVIOUS,"medium-worker.jl"))
