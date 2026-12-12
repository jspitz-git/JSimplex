module SingletonUpperProbe

const JS=Main.JS
const P=Main.PackedPair
const Original=Main.PairedUpperKernel
const ACTIVE=Ref(false)
const SAMPLES=Dict{String,Any}[]
const CALLS=Ref(0)
const HITS=Ref(0)
const BUILDS=Ref(0)
const SCANNED=Ref(0)
const UPDATES=Ref(0)
const TOUCHED=Ref(0)
const PREP_NS=Ref(UInt64(0))
const BUILD_NS=Ref(UInt64(0))
const UPDATE_NS=Ref(UInt64(0))
const DIRTY_NS=Ref(UInt64(0))
const PEAK_BYTES=Ref(0)

mutable struct Cache
    factor::WeakRef
    upper::WeakRef
    order::WeakRef
    diagonal::Vector{Float64}
    age::Int
    valid::Bool
    pending::Bool
end
const CACHE=Cache(WeakRef(nothing),WeakRef(nothing),WeakRef(nothing),Float64[],-1,false,false)

@inline function singleton(col,id,order)
    ids=col.indices.ids
    if length(ids)==1 && ids[1]==id && col.indices.order===order && length(col.values)==1
        d=col.values[1]
        isfinite(d) && !iszero(d) && return d
    end
    return 0.0
end

function rebuild!(diag,upper,columns,order)
    fill!(resize!(diag,length(order.order)),0.0)
    for j in columns
        id=order.order[j]
        diag[id]=singleton(upper[j],id,order)
    end
    return diag
end

@inline function owns(c,f,order)
    return c.factor.value===f && c.upper.value===f.upper && c.order.value===order
end

function prepare!(f,columns,order,data)
    rows=f.row_cache
    n=length(f.upper)
    if !(rows.upper_prefix_safe && !rows.upper_dirty && columns===rows.active_upper &&
         length(columns)==length(order.order)==length(data)==n)
        return false
    end
    c=CACHE
    age=length(f.updates)
    if !(owns(c,f,order) && c.valid && c.age==age)
        started=time_ns()
        c.valid=false
        rebuild!(c.diagonal,f.upper,columns,order)
        c.factor=WeakRef(f)
        c.upper=WeakRef(f.upper)
        c.order=WeakRef(order)
        c.age=age
        c.valid=true
        BUILD_NS[]+=time_ns()-started
        BUILDS[]+=1
        SCANNED[]+=length(columns)
        PEAK_BYTES[]=max(PEAK_BYTES[],sizeof(c.diagonal.ref.mem))
    end
    return true
end

function dirty!(f)
    if ACTIVE[]
        started=time_ns()
        c=CACHE
        order=JS._upper_order(f.upper)
        matched=order !== nothing && owns(c,f,order)
        c.pending=matched && c.valid && c.age+1==length(f.updates)
        matched && (c.valid=false)
        DIRTY_NS[]+=time_ns()-started
    end
    columns=Main.DiagonalSigns.dirty!(f)
    if ACTIVE[]
        CACHE.pending=false
    end
    return columns
end

# Called only from the successful, previously certified support refresh.
function publish!(f,first,last)
    c=CACHE
    c.pending || return nothing
    started=time_ns()
    rows=f.row_cache
    order=JS._upper_order(f.upper)
    if owns(c,f,order) && rows.upper_prefix_safe && !rows.upper_dirty &&
            length(c.diagonal)==length(rows.active_upper)==last
        checked=1
        for cid in f.support
            j=f.positions[cid]
            if first<=j<last
                id=order.order[j]
                c.diagonal[id]=singleton(f.upper[j],id,order)
                checked+=1
            end
        end
        id=order.order[last]
        c.diagonal[id]=singleton(f.upper[last],id,order)
        c.age=length(f.updates)
        c.valid=true
        TOUCHED[]+=checked
        UPDATES[]+=1
    end
    UPDATE_NS[]+=time_ns()-started
    return nothing
end

function cached!(mode,data,upper,columns,order,sx,sy,cache)
    for j in Iterators.reverse(columns)
        id=order.order[j]
        d=@inbounds cache[id]
        if iszero(d)
            Original.physical!(mode,data,upper,(j,),order,sx,sy)
        else
            a=P.firstlane(data[id])/d
            b=P.secondlane(data[id])/d
            data[id]=P.pack(a,b)
        end
    end
    return nothing
end

same_bits(a,b) = reinterpret(UInt64,a)==reinterpret(UInt64,b)

function fixture!()
    order=JS.UpperRowOrder(4)
    other=JS.UpperRowOrder([1,2,4,3],[1,2,4,3])
    col(ids,values,map=order) =
        JS.PackedUpperColumn{Float64}(JS.UpperRowIndices(ids,map),values)
    mode=Val(false)
    for upper in (
        [col([1],[-1.]),col([2],[3.]),col([1,3],[0.,4.]),col([3,4],[-1.,5.])],
        [col([1],[-1.]),col([1,2],[0.2,2.]),col([1,2,3],[2.,-3.,5.]),col([1,2,3,4],[1.,2.,3.,4.])],
        [col(Int[],Float64[]),col([2],[0.]),col([3],[Inf]),col([4],[-1.],other)]
    ), sx in (false,true), sy in (false,true)
        columns=1:4
        diag=rebuild!(Float64[],upper,columns,order)
        data=[P.pack(-0.,0.),P.pack(0.,nextfloat(0.)),P.pack(-2.,3.),P.pack(5.,-4.)]
        ref,trial=copy(data),copy(data)
        Original.physical!(mode,ref,upper,columns,order,sx,sy)
        cached!(mode,trial,upper,columns,order,sx,sy,diag)
        @assert same_bits(ref,trial)
    end
    return 12
end
const FIXTURES=Ref(0)

function sample!(mode,data,f,columns,order,sx,sy,call)
    c=CACHE
    rebuilt=rebuild!(Float64[],f.upper,columns,order)
    @assert same_bits(c.diagonal,rebuilt) "singleton cache differs at call $call"
    ref=copy(data)
    trial=copy(data)
    Original.physical!(mode,ref,f.upper,columns,order,sx,sy)
    cached!(mode,trial,f.upper,columns,order,sx,sy,c.diagonal)
    @assert same_bits(ref,trial) "paired upper differs at call $call"
    times=zeros(Int64,2,2)
    for (pair,arms) in enumerate(((1,2),(2,1)))
        for rep in 1:6, arm in arms
            copyto!(trial,data)
            start=time_ns()
            if arm==1
                Original.physical!(mode,trial,f.upper,columns,order,sx,sy)
            else
                cached!(mode,trial,f.upper,columns,order,sx,sy,c.diagonal)
            end
            times[arm,pair]+=time_ns()-start
        end
        @assert same_bits(ref,trial)
    end
    old_bytes=@allocated Original.physical!(mode,copyto!(trial,data),f.upper,columns,order,sx,sy)
    new_bytes=@allocated cached!(mode,copyto!(trial,data),f.upper,columns,order,sx,sy,c.diagonal)
    push!(SAMPLES,Dict("call"=>call,"age"=>length(f.updates),"columns"=>length(columns),
        "cached_columns"=>count(!iszero,c.diagonal),"reference_ns"=>times[1,:],
        "cached_ns"=>times[2,:],"repeats"=>6,"reference_allocated_bytes"=>old_bytes,
        "cached_allocated_bytes"=>new_bytes))
    return nothing
end

function live!(mode,data,f,columns,order,sx,sy)
    if ACTIVE[]
        call=(CALLS[]+=1)
        started=time_ns()
        ready=prepare!(f,columns,order,data)
        PREP_NS[]+=time_ns()-started
        if ready
            HITS[]+=1
            (call-1)%247==0 && sample!(mode,data,f,columns,order,sx,sy,call)
        end
    end
    Original.physical!(mode,data,f.upper,columns,order,sx,sy)
    return nothing
end

function support_definition(path)
    mod=only(ex for ex in Meta.parseall(read(path,String)).args if Meta.isexpr(ex,:module))
    ex=only(x for x in mod.args[end].args if Meta.isexpr(x,:function) && x.args[1] == :(refresh!(f,c)))
    inner=Main.SupportRefresh.replace_once(ex,:(rows.upper_dirty_from = last + 1), quote
        rows.upper_dirty_from=last+1
        Main.SingletonUpperProbe.publish!(f,first,last)
    end)
    return inner
end

function install!()
    path=joinpath(pwd(),"diagnostics/ft-upper-support-integrated/reproduce/support-refresh.jl")
    Core.eval(Main.SupportRefresh,support_definition(path))
    @eval JS function _dense_upper_columns(f::Main.ChainFT.Factor{Float64})
        cache=f.row_cache
        return cache.upper_dirty ? Main.SingletonUpperProbe.dirty!(f) : cache.active_upper
    end
    path=joinpath(pwd(),"diagnostics/ft-ftran-history-integrated/reproduce/paired.jl")
    kernel=Main.PairedUpperDiagonal.kernel_definition(path)
    candidate=Main.SparseElimination.replace_checked(kernel,
        :(Main.PairedUpperKernel.physical!(mode,upper_data,f.upper,columns,order,sx,sy)),
        :(Main.SingletonUpperProbe.live!(mode,upper_data,f,columns,order,sx,sy)))
    Core.eval(Main.PackedPair,candidate)
    FIXTURES[]=fixture!()
    return nothing
end

report()=Dict("calls"=>CALLS[],"cache_hits"=>HITS[],"builds"=>BUILDS[],"columns_rebuilt"=>SCANNED[],
   "incremental_updates"=>UPDATES[],"columns_updated"=>TOUCHED[],
   "prepare_ns"=>Int(PREP_NS[]),"build_ns"=>Int(BUILD_NS[]),"update_ns"=>Int(UPDATE_NS[]),
   "dirty_gate_ns"=>Int(DIRTY_NS[]),"peak_bytes"=>PEAK_BYTES[],"samples"=>SAMPLES,"fixtures"=>FIXTURES[])

end
