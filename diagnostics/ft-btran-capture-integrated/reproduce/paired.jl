module PackedPair

const JS = Main.JS
const A = Main.AdaptiveFtran
const Lane = NTuple{2,VecElement{Float64}}
const PackedPairCalls = Ref(0)
const FallbackCalls = Ref(0)
const MaximumPackedPayload = Ref(0)
@inline pack(x,y) = (VecElement(x), VecElement(y))
@inline firstlane(v::Lane) = v[1].value
@inline secondlane(v::Lane) = v[2].value

@inline subtract_pair(::Val{false}, dest, c, source) =
    pack(firstlane(dest)-firstlane(c)*firstlane(source),
         secondlane(dest)-secondlane(c)*secondlane(source))

@inline function apply!(mode, data, row, coefficient, source, ::Val{group}) where group
    @inbounds dest = data[row]
    result = if group == 4
        subtract_pair(mode, dest, pack(coefficient,coefficient), source)
    elseif group == 2
        pack(firstlane(dest)-coefficient*firstlane(source),secondlane(dest))
    else
        pack(firstlane(dest),secondlane(dest)-coefficient*secondlane(source))
    end
    @inbounds data[row] = result
    nothing
end

@inline function lower_column!(mode, L, rowdata, values, first_slot, last_slot, group)
    @inbounds for k in first_slot:last_slot
        apply!(mode,rowdata,L.rowval[k],L.nzval[k],values,group)
    end
end

function lower!(mode, rowdata, L, sx, sy)
    @inbounds for j in eachindex(rowdata)
        values = rowdata[j]
        a = firstlane(values)
        b = secondlane(values)
        ax = !sx || !iszero(a)
        ay = !sy || !iszero(b)
        start = L.colptr[j]+1
        stop = L.colptr[j+1]-1
        if ax && ay
            lower_column!(mode,L,rowdata,values,start,stop,Val(4))
        elseif ax
            lower_column!(mode,L,rowdata,values,start,stop,Val(2))
        elseif ay
            lower_column!(mode,L,rowdata,values,start,stop,Val(3))
        end
    end
end

@inline function upper_column!(mode, col, diag, rowdata, values, group)
    ids = col.indices.ids
    if !isempty(ids) && ids[end] == diag
        @inbounds for k in 1:length(ids)-1
            apply!(mode,rowdata,ids[k],col.values[k],values,group)
        end
    else
        @inbounds for k in eachindex(ids)
            ids[k] == diag && continue
            apply!(mode,rowdata,ids[k],col.values[k],values,group)
        end
    end
end

function upper!(mode, rowdata, upper, columns, order, sx, sy)
    for j in Iterators.reverse(columns)
        col = upper[j]
        diag = order.order[j]
        d = JS._upper_diagonal(col,j)
        a = firstlane(rowdata[diag])/d
        b = secondlane(rowdata[diag])/d
        values = pack(a,b)
        rowdata[diag] = values
        ax = !sx || !iszero(a)
        ay = !sy || !iszero(b)
        if ax && ay
            upper_column!(mode,col,diag,rowdata,values,Val(4))
        elseif ax
            upper_column!(mode,col,diag,rowdata,values,Val(2))
        elseif ay
            upper_column!(mode,col,diag,rowdata,values,Val(3))
        end
    end
end

struct Scratch
    before::Vector{Lane}
    after::Vector{Lane}
end
Scratch() = Scratch(Lane[],Lane[])

# Read-only view lets the original prepared-spike helper perform the same
# copy using the same order and reuse the original prepared slots.
struct FirstLane <: AbstractVector{Float64}
    data::Vector{Lane}
end
Base.IndexStyle(::Type{FirstLane}) = IndexLinear()
Base.size(a::FirstLane) = size(a.data)
Base.getindex(a::FirstLane,i::Int) = firstlane(a.data[i])

function unpack!(x,y,data)
    for i in eachindex(data)
        x[i]=firstlane(data[i])
        y[i]=secondlane(data[i])
    end
end

function check_bits(data,x,y)
    for i in eachindex(data)
        @assert reinterpret(UInt64,firstlane(data[i]))==reinterpret(UInt64,x[i])
        @assert reinterpret(UInt64,secondlane(data[i]))==reinterpret(UInt64,y[i])
    end
    nothing
end

function reset!()
    PackedPairCalls[]=0
    FallbackCalls[]=0
    MaximumPackedPayload[]=0
end

function report(enabled)
    Dict("interleaved"=>enabled, "simd"=>false, "audit_calls"=>PackedPairCalls[],
        "audit_fallbacks"=>FallbackCalls[], "observed_payload_max_bytes"=>MaximumPackedPayload[],
        "live_payload_bytes"=>sum(sizeof(s.packed_before)+sizeof(s.packed_after)
                                  for s in values(Main.PairFT.STATES);init=0))
end

function kernel!(mode,out,s,f,a,b,scratch)
    # Aliases and exceptional execution modes use the pinned original.
    if !A.ENABLED || !A.environment() || Base.mightalias(out,a)
        A.AUDIT && (FallbackCalls[]+=1)
        return Main.PairFT._packed_reference_kernel!(out,s,f,a,b)
    end
    out===f.work && throw(ArgumentError("destination must not alias the factorization work storage"))
    n=JS._check_triangular_dimensions(f,out,a)
    length(b)==n && length(s.tau)==length(s.work)==n || throw(DimensionMismatch("paired RHS dimension"))
    (Base.mightalias(out,b)||Base.mightalias(out,s.tau)||Base.mightalias(s.work,f.work)||
     Base.mightalias(s.tau,a)||Base.mightalias(s.tau,b)) && throw(ArgumentError("paired RHS alias"))
    # Original ordering of both invalidations, prepared-slot selection and backend check.
    JS._invalidate_prepared_destination!(f,out)
    JS._invalidate_prepared_destination!(f,out)
    entry=JS._begin_prepared_spike!(f,out)
    base=f.base
    isnothing(base.diagonal)&&isnothing(base.fallback)||error("unsupported paired backend")
    lower_data=resize!(scratch.before,n)
    upper_data=resize!(scratch.after,n)
    if A.AUDIT && Main.PairFT.ACTIVE[]
        PackedPairCalls[]+=1
        MaximumPackedPayload[]=max(MaximumPackedPayload[],sizeof(lower_data)+sizeof(upper_data))
    end
    gx=true;gy=true;nx=0;ny=0
    for row in eachindex(out)
        original=base.row_order[row]
        if base.divide_scaling
            x=a[original]/base.scaling[original]
            y=b[original]/base.scaling[original]
        else
            x=a[original]*base.scaling[original]
            y=b[original]*base.scaling[original]
        end
        lower_data[row]=pack(x,y)
        gx &= A.seed_safe(x);gy &= A.seed_safe(y)
        nx+=!iszero(x);ny+=!iszero(y)
    end
    lower_ok=A.environment()&&A.lower_ok(f)
    sx=lower_ok&&A.sparse(gx,nx,n)
    sy=lower_ok&&A.sparse(gy,ny,n)
    if A.AUDIT
        unpack!(out,s.tau,lower_data)
        A.lower!(out,s.tau,f,sx,sy)
    end
    lower!(mode,lower_data,base.lower,sx,sy)
    A.AUDIT && check_bits(lower_data,out,s.tau)
    cache=JS._sync_triangular_rows!(f)
    for (target,origin,multiplier) in cache.operations
        o=lower_data[origin];t=lower_data[target]
        lower_data[target]=pack(firstlane(t)+multiplier*firstlane(o),
                                secondlane(t)+multiplier*secondlane(o))
    end
    order=isempty(f.upper) ? nothing : f.upper[1].indices.order
    if isnothing(order)
        @assert n==0
    else
        gx=true;gy=true;nx=0;ny=0
        for row in 1:n
            value=lower_data[cache.order[row]]
            upper_data[order.order[row]]=value
            x=firstlane(value);y=secondlane(value)
            gx &= A.seed_safe(x);gy &= A.seed_safe(y)
            nx+=!iszero(x);ny+=!iszero(y)
        end
        JS._save_prepared_spike!(entry,FirstLane(upper_data),order)
        columns=JS._dense_upper_columns(f)
        upper_ok=A.environment()&&f.row_cache.upper_prefix_safe
        sx=upper_ok&&A.sparse(gx,nx,n)
        sy=upper_ok&&A.sparse(gy,ny,n)
        if A.AUDIT
            unpack!(f.work,s.work,upper_data)
            A.upper!(f.work,s.work,f,columns,order,sx,sy)
        end
        upper!(mode,upper_data,f.upper,columns,order,sx,sy)
        A.AUDIT && check_bits(upper_data,f.work,s.work)
        for column in 1:n
            dest=f.column_order[column]
            physical=order.order[column]
            val=upper_data[physical]
            x=firstlane(val);y=secondlane(val)
            # Materialize the original scratch state in the same output pass.
            out[dest]=x;s.tau[dest]=y
            f.work[physical]=x;s.work[physical]=y
        end
    end
    JS._finish_prepared_spike!(entry,out)
    s.factor_id=objectid(f);s.upper_id=objectid(f.upper);s.age=length(f.updates)
    if Main.PairFT.AUDIT
        Main.PairFT.SHARED_ENTRY_ESTIMATE[]+=Main.PairFT.nnz_local(base.lower)+
            sum(length(c.indices) for c in f.upper;init=0)
    end
    out
end

end
