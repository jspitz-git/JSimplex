module SingletonRebuildCensus

const K=Main.PairedSingletonCache
const JS=Main.JS
const ACTIVE=Ref(false)
const CALLS=Ref(0)
const DIRTY_EVENTS=Ref(0)
const FULL=Dict{String,Vector{Int64}}()
const DETAIL=Dict{String,Int}()
const SUFFIX=Float64[]
const SUPPORT=Float64[]
const METRICS=["builds","full_columns","full_ns","suffix_checks","suffix_columns","suffix_ns",
               "support_checks","support_columns","support_ns"]

mutable struct Event
    owner::UInt
    upper::UInt
    order::UInt
    age::Int
    first::Int
    pending::Bool
    trusted_prefix::Bool
    support_proven::Bool
    reason::Symbol
    detail::Symbol
end
const EVENT=Event(0,0,0,-1,0,false,false,false,:none,:none)
const BEFORE=Ref((UInt(0),-1,:none))
const AFTER=Ref((UInt(0),-1,:none))

function before_update!(f)
    ACTIVE[] || return nothing
    c=get(Main.SparseRoute.STATES,f,nothing)
    rows=f.row_cache
    why = if c===nothing
        :no_sign_context
    elseif !rows.upper_prefix_safe
        :unsafe_prefix
    elseif rows.upper_dirty
        :prior_index_dirty
    elseif length(rows.active_upper)!=length(f.upper)
        :prior_index_partial
    elseif c.owner!=objectid(f) || c.sign_order!==JS._upper_order(f.upper)
        :no_valid_sign_order
    else
        :tracked
    end
    BEFORE[]=(objectid(f),length(f.updates)+1,why)
    return nothing
end

function after_update!(f,c,first)
    ACTIVE[] || return nothing
    rows=f.row_cache
    why = if c===nothing
        :not_tracked_before_update
    elseif !rows.upper_prefix_safe
        :unsafe_after_update
    elseif !rows.upper_dirty || rows.upper_dirty_from!=first
        :different_dirty_bound
    elseif !f.values_cache.valid
        :invalid_values_after_update
    else
        :ticket_recorded
    end
    AFTER[]=(objectid(f),length(f.updates),why)
    return nothing
end

function begin_dirty!(f,order,pending)
    ACTIVE[] || return nothing
    e=EVENT
    rows=f.row_cache
    signs=get(Main.SparseRoute.STATES,f,nothing)
    e.owner=objectid(f)
    e.upper=objectid(f.upper)
    e.order=objectid(order)
    e.age=length(f.updates)
    e.first=rows.upper_dirty_from
    e.pending=pending
    e.support_proven=false
    e.detail=:none
    e.trusted_prefix=signs!==nothing && order!==nothing &&
        rows.upper_prefix_safe && signs.sign_order===order && signs.owner==objectid(f)
    e.reason = signs===nothing ? :no_sign_context :
               signs.sign_order===nothing ? :no_published_sign_order :
               e.trusted_prefix ? :support_route : :invalid_sign_context
    DIRTY_EVENTS[]+=1
    return nothing
end

function support_refresh!(f,c,first,last,eligible)
    ACTIVE[] || return nothing
    e=EVENT
    @assert e.owner==objectid(f) && e.first==first && e.age==length(f.updates)
    rows=f.row_cache
    values=f.values_cache
    ticket=c.support_age==e.age && c.support_first==first
    complete=length(rows.active_upper)==last
    value_proof=values.valid && values.age==e.age && values.upper_id==objectid(f.upper)
    budget=length(f.support)+1<=(last-first+1)÷4
    e.support_proven=ticket && complete && value_proof
    @assert eligible==(e.support_proven && budget)
    if eligible
        e.reason=:support_check_rejected
    elseif !ticket
        e.reason=:missing_update_ticket
        if AFTER[][1:2]==(e.owner,e.age)
            e.detail=AFTER[][3]
            if e.detail===:not_tracked_before_update && BEFORE[][1:2]==(e.owner,e.age)
                e.detail=BEFORE[][3]
            end
        else
            e.detail=:untracked_update_path
        end
    elseif !complete
        e.reason=:partial_active_list
    elseif !value_proof
        e.reason=:invalid_values_certificate
    else
        e.reason=:support_budget
    end
    return nothing
end

function suffix!(diag,f,order,first,last)
    for j in first:last
        id=order.order[j]
        diag[id]=K.singleton(f.upper[j],id,order)
    end
    return last-first+1
end

# Reapply precisely the same touched-ID traversal as the integrated publisher.
function touched!(diag,f,order,first,last)
    count=1
    for cid in f.support
        j=f.positions[cid]
        if first<=j<last
            id=order.order[j]
            diag[id]=K.singleton(f.upper[j],id,order)
            count+=1
        end
    end
    id=order.order[last]
    diag[id]=K.singleton(f.upper[last],id,order)
    return count
end

function rebuild!(c,f,columns,order,age)
    ACTIVE[] || return K.rebuild!(c.diagonal,f.upper,columns,order)
    e=EVENT
    owns=K.owns(c,f,order)
    same_refresh=e.owner==objectid(f) && e.upper==objectid(f.upper) &&
                 e.order==objectid(order) && e.age==age
    reason=if isempty(c.diagonal)
        :first_build
    elseif !owns
        age==0 ? :refactorized : :different_factor_or_order
    elseif !same_refresh
        :no_matching_dirty_refresh
    elseif !e.pending || c.age+1!=age
        :no_prior_consecutive_cache
    else
        e.reason
    end
    n=length(f.upper)
    # The original index refresh has already validated and published a
    # complete active list and reusable prefix. No original guard is bypassed.
    reusable=owns && same_refresh && e.pending && c.age+1==age &&
             e.trusted_prefix && 1<=e.first<=n && length(c.diagonal)==n
    suffix=reusable && e.first>1
    support=reusable && e.support_proven
    suffix_cols=support_cols=0
    suffix_ns=support_ns=UInt64(0)
    if suffix
        dest=copyto!(resize!(SUFFIX,n),c.diagonal)
        started=time_ns()
        suffix_cols=suffix!(dest,f,order,e.first,n)
        suffix_ns=time_ns()-started
    end
    if support
        dest=copyto!(resize!(SUPPORT,n),c.diagonal)
        started=time_ns()
        support_cols=touched!(dest,f,order,e.first,n)
        support_ns=time_ns()-started
    end
    started=time_ns()
    full=K.rebuild!(c.diagonal,f.upper,columns,order)
    full_ns=time_ns()-started
    if suffix
        @assert reinterpret(UInt64,SUFFIX)==reinterpret(UInt64,full) (CALLS[],age,e.first,reason)
    end
    if support
        @assert reinterpret(UInt64,SUPPORT)==reinterpret(UInt64,full) (CALLS[],age,e.first,reason)
    end
    if reason===:missing_update_ticket
        key=string(e.detail)
        DETAIL[key]=get(DETAIL,key,0)+1
    end
    v=get!(() -> zeros(Int64,length(METRICS)),FULL,string(reason))
    for (i,x) in enumerate((1,n,full_ns,Int(suffix),suffix_cols,suffix_ns,
                           Int(support),support_cols,support_ns))
        v[i]+=Int64(x)
    end
    return full
end

function parsed(path,name)
    ex=only(x for x in Meta.parseall(read(path,String)).args if Meta.isexpr(x,:module) && x.args[2]===name)
    return ex.args[end].args
end

function getmethod(body,name)
    return only(y for x in body if x isa Expr for y in (x,x.args...) if
        Meta.isexpr(y,:function) && y.args[1].args[1]===name)
end

function install!()
    support=joinpath(pwd(),"diagnostics/ft-upper-support-integrated/reproduce/support-refresh.jl")
    refresh=Main.PairedSingletonIntegration.support_definition(support)
    body=refresh.args[end].args
    i=only(findall(==(:(clear!(c))),body))
    insert!(body,i,:(Main.SingletonRebuildCensus.support_refresh!(f,c,first,last,eligible)))
    Core.eval(Main.SupportRefresh,refresh)
    base=parsed(support,:SupportRefresh)
    for (name,observation) in ((:before_update!,:(Main.SingletonRebuildCensus.before_update!(f))),
                              (:after_update!,:(Main.SingletonRebuildCensus.after_update!(f,c,first))))
        method=getmethod(base,name)
        pushfirst!(method.args[end].args,observation)
        Core.eval(Main.SupportRefresh,method)
    end
    cache=parsed(joinpath(pwd(),"diagnostics/ft-paired-upper-singleton-cache-integrated/reproduce/cache.jl"),:PairedSingletonCache)
    dirty=getmethod(cache,:dirty!)
    body=dirty.args[end].args
    i=only(findall(==(:(matched && (c.valid=false))),body))
    insert!(body,i,:(Main.SingletonRebuildCensus.begin_dirty!(f,order,c.pending)))
    Core.eval(K,dirty)
    prepare=getmethod(cache,:prepare!)
    ex=Main.SparseElimination.replace_checked(prepare,
        :(rebuild!(c.diagonal,f.upper,columns,order)),
        :(Main.SingletonRebuildCensus.rebuild!(c,f,columns,order,age)))
    pushfirst!(ex.args[end].args,:(Main.SingletonRebuildCensus.ACTIVE[] && (Main.SingletonRebuildCensus.CALLS[]+=1)))
    Core.eval(K,ex)
    return nothing
end

report()=Dict("calls"=>CALLS[],"dirty_events"=>DIRTY_EVENTS[],"metrics"=>METRICS,
              "rebuilds"=>FULL,"missing_ticket_details"=>DETAIL)
end
