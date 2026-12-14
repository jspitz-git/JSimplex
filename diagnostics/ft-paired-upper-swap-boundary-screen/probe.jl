module SwapBoundaryProbe

const F = Main.PairedUpperFusion
const P = Main.PackedPair
const K = Main.PairedSingletonCache
const ACTIVE = Ref(false)
const REFERENCE = Ref(0)
const CALLS = Ref(0)
const HITS = Ref(0)
const TOTAL = Ref(0)
const REF_COLUMNS = Ref(0)
const CAND_COLUMNS = Ref(0)
const SWAPS = Ref(0)
const REF_GROWTH = Ref(0)
const CAND_GROWTH = Ref(0)
const SAMPLES = Dict{String,Any}[]
const REPEATS = 6

# Keep a diagnostic copy of the old bound under the same validity guards.
function publication(ex)
    edit = Main.SparseElimination.replace_checked
    ex = edit(ex, :(prefix = Main.PairedUpperFusion.shifted(f,first)), quote
        prefix = Main.PairedUpperFusion.shifted(f,first)
        reference = Main.PairedUpperFusion.reference_shift(f,first)
        Main.SwapBoundaryProbe.note_swap!(f)
    end)
    ex = edit(ex, :(prefix = Main.PairedUpperFusion.trim(prefix,j,d)), quote
        prefix = Main.PairedUpperFusion.trim(prefix,j,d)
        reference = Main.PairedUpperFusion.trim(reference,j,d)
    end)
    return edit(ex, :(Main.PairedUpperFusion.publish_prefix!(prefix,last,order,c.diagonal)), quote
        Main.PairedUpperFusion.publish_prefix!(prefix,last,order,c.diagonal)
        Main.SwapBoundaryProbe.published!(prefix,reference,last,order,c.diagonal)
    end)
end

function note_swap!(f)
    ACTIVE[] && (SWAPS[] += !isempty(last(f.updates).swapped_rows))
    return nothing
end

function published!(candidate,reference,last,order,diag)
    limit = min(last,reference+F.GROW_LIMIT)
    ref_checks = 0
    while reference < limit
        ref_checks += 1
        iszero(diag[order.order[reference+1]]) && break
        reference += 1
    end
    REFERENCE[] = reference
    if ACTIVE[]
        REF_GROWTH[] += ref_checks
        # The candidate inspected one terminating miss if it stopped early.
        stop = F.PREFIX[]
        CAND_GROWTH[] += stop - candidate + (stop < min(last,candidate+F.GROW_LIMIT))
    end
    return nothing
end

same_bits(a,b) = reinterpret(UInt64,a) == reinterpret(UInt64,b)

function same_output(a,b)
    return same_bits(a.out,b.out) && same_bits(a.tau,b.tau) &&
           same_bits(a.work,b.work) && same_bits(a.second_work,b.second_work)
end

function replay!(mode,data,f,columns,order,sx,sy,cache,prefix,result)
    if prefix > 0
        F.fused!(mode,data,f.upper,columns,order,sx,sy,cache,f.column_order,prefix,result)
    else
        K.cached!(mode,data,f.upper,columns,order,sx,sy,cache)
        F.emit!(data,f.column_order,order,result,1,length(data))
    end
    return nothing
end

function measure_pair!(mode,trial,input,result,args,prefixes,arms)
    times = zeros(UInt64,2)
    for _ in 1:REPEATS, arm in arms
        copyto!(trial,input)
        start = time_ns()
        replay!(mode,trial,args...,prefixes[arm],result)
        times[arm] += time_ns()-start
    end
    return Int.(times)
end

function contiguous_slots(f,order,prefix)
    prefix == 0 && return 0
    count, run = 0,1
    for j in 2:prefix
        if order.order[j] == order.order[j-1]+1 &&
           f.column_order[j] == f.column_order[j-1]+1
            run += 1
        else
            run >= 8 && (count += run)
            run = 1
        end
    end
    return count + (run >= 8 ? run : 0)
end

function sample!(mode,data,f,columns,order,sx,sy,call,reference,candidate)
    diag = K.CACHE.diagonal
    @assert same_bits(diag,K.rebuild!(Float64[],f.upper,columns,order))
    @assert columns == 1:length(data)
    exact = 0
    for j in columns
        iszero(diag[order.order[j]]) && break
        exact += 1
    end
    @assert 0 <= reference <= candidate <= exact
    n = length(data)
    result = F.Output(ntuple(_ -> Vector{Float64}(undef,n),4)...)
    trial = copy(data)
    args = (f,columns,order,sx,sy,diag)
    expected_data = copy(data)
    K.cached!(mode,expected_data,f.upper,columns,order,sx,sy,diag)
    expected = F.Output(ntuple(_ -> Vector{Float64}(undef,n),4)...)
    F.emit!(expected_data,f.column_order,order,expected,1,n)
    for prefix in (reference,candidate)
        replay!(mode,copyto!(trial,data),args...,prefix,result)
        @assert same_output(expected,result)
    end
    pairs = [measure_pair!(mode,trial,data,result,args,(reference,candidate),arms)
             for arms in ((1,2),(2,1))]
    old_bytes = @allocated replay!(mode,copyto!(trial,data),args...,reference,result)
    new_bytes = @allocated replay!(mode,copyto!(trial,data),args...,candidate,result)
    @assert same_output(expected,result)
    push!(SAMPLES,Dict("call"=>call,"age"=>length(f.updates),"columns"=>n,
        "reference_prefix"=>reference,"candidate_prefix"=>candidate,"exact_prefix"=>exact,
        "contiguous_slots"=>contiguous_slots(f,order,candidate),"reference_ns"=>[t[1] for t in pairs],
        "candidate_ns"=>[t[2] for t in pairs],"reference_bytes"=>old_bytes,"candidate_bytes"=>new_bytes))
    return nothing
end

function observe!(ready,mode,data,f,columns,order,sx,sy,audit)
    ACTIVE[] || return nothing
    call = (CALLS[] += 1)
    TOTAL[] += length(columns)
    HITS[] += ready
    if ready && !audit
        reference,candidate = REFERENCE[],F.PREFIX[]
        REF_COLUMNS[] += reference
        CAND_COLUMNS[] += candidate
        (call-1) % 247 == 0 && sample!(mode,data,f,columns,order,sx,sy,call,reference,candidate)
    end
    return nothing
end

report() = Dict("calls"=>CALLS[],"cache_hits"=>HITS[],"columns"=>TOTAL[],"swaps"=>SWAPS[],
    "reference_columns"=>REF_COLUMNS[],"candidate_columns"=>CAND_COLUMNS[],
    "reference_growth"=>REF_GROWTH[],"candidate_growth"=>CAND_GROWTH[],
    "repeats"=>REPEATS,"samples"=>SAMPLES)

end
