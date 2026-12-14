module BoundaryProbe

const K = Main.PairedSingletonCache
const P = Main.PackedPair
const JS = Main.JS
const M = Main.PairedUpperMaterialization
const B = Main.PairedUpperBoundary
const SAMPLES = Dict{String,Any}[]
const REPEATS = 6

same_bits(a,b) = reinterpret(UInt64,a) == reinterpret(UInt64,b)
same_output(a,b) = same_bits(a.out,b.out) && same_bits(a.tau,b.tau) &&
                   same_bits(a.work,b.work) && same_bits(a.second_work,b.second_work)

function check_fixtures!()
    order = JS.UpperRowOrder(4)
    other = JS.UpperRowOrder([1,2,4,3],[1,2,4,3])
    col(ids,values,map=order) = JS.PackedUpperColumn{Float64}(JS.UpperRowIndices(ids,map),values)
    systems = (
        [col([1],[-1.]),col([2],[3.]),col([1,3],[0.,4.]),col([3,4],[-1.,5.])],
        [col([1],[-1.]),col([1,2],[0.2,2.]),col([1,2,3],[2.,-3.,5.]),col([1,2,3,4],[1.,2.,3.,4.])],
        [col(Int[],Float64[]),col([2],[0.]),col([3],[Inf]),col([4],[-1.],other)])
    n = 0
    mode = Val(false)
    for upper in systems, sx in (false,true), sy in (false,true), columns in (1:4,1:3)
        diag = K.rebuild!(Float64[],upper,columns,order)
        data = [P.pack(-0.,0.),P.pack(0.,nextfloat(0.)),P.pack(-2.,3.),P.pack(5.,-4.)]
        exact = layout(columns,order,diag)
        rebuilt = Float64[]
        @assert B.rebuild_prefix!(rebuilt,upper,columns,order) == exact
        @assert same_bits(rebuilt,diag)
        prefix = exact
        destinations = [4,2,1,3]
        output = M.Output(4)
        args = (upper,columns,order,sx,sy,diag,destinations,prefix,output)
        M.reference!(mode,copy(data),args...)
        expected = M.snapshot(output)
        for boundary in (0,prefix)
            trial_args = (upper,columns,order,sx,sy,diag,destinations,boundary,output)
            M.fused!(mode,copy(data),trial_args...)
            @assert same_output(expected,output)
            n += 1
        end
    end
    return n
end

function time_pair(reference::F, candidate::G, mode, trial, input, args, pair) where {F,G}
    t_reference = t_candidate = UInt64(0)
    for _ in 1:REPEATS
        if pair == 1
            copyto!(trial,input)
            start = time_ns()
            reference(mode,trial,args...)
            t_reference += time_ns()-start
            copyto!(trial,input)
            start = time_ns()
            candidate(mode,trial,args...)
            t_candidate += time_ns()-start
        else
            copyto!(trial,input)
            start = time_ns()
            candidate(mode,trial,args...)
            t_candidate += time_ns()-start
            copyto!(trial,input)
            start = time_ns()
            reference(mode,trial,args...)
            t_reference += time_ns()-start
        end
    end
    return Int(t_reference),Int(t_candidate)
end

function measure!(kernel::F, mode, trial, input, expected, args) where {F}
    copyto!(trial,input)
    kernel(mode,trial,args...)
    @assert same_output(expected,last(args))
    times = (time_pair(M.reference!,kernel,mode,trial,input,args,1),
             time_pair(M.reference!,kernel,mode,trial,input,args,2))
    allocated = @allocated kernel(mode,copyto!(trial,input),args...)
    @assert same_output(expected,last(args))
    return Dict("ref_ns"=>[t[1] for t in times],"candidate_ns"=>[t[2] for t in times],
                "allocation_bytes"=>allocated)
end

function layout(columns,order,diag)
    prefix = 0
    for j in columns
        iszero(diag[order.order[j]]) && break
        prefix += 1
    end
    return prefix
end

function rebuild_times(f,columns,order,expected,prefix)
    trial = similar(expected)
    @assert B.rebuild_prefix!(trial,f.upper,columns,order) == prefix
    @assert same_bits(expected,trial)
    times = zeros(UInt64,2,2)
    for (pair,arms) in enumerate(((1,2),(2,1))), _ in 1:4, arm in arms
        start = time_ns()
        if arm == 1
            K.rebuild!(trial,f.upper,columns,order)
        else
            B.rebuild_prefix!(trial,f.upper,columns,order)
        end
        times[arm,pair] += time_ns()-start
    end
    @assert same_bits(expected,trial)
    return Dict("ref_ns"=>Int.(times[1,:]),"candidate_ns"=>Int.(times[2,:]))
end

function sample!(mode,data,f,columns,order,sx,sy,call)
    c = K.CACHE
    @assert same_bits(c.diagonal,K.rebuild!(Float64[],f.upper,columns,order))
    @assert columns == 1:length(data)
    exact = layout(columns,order,c.diagonal)
    prefix = B.PREFIX[]
    cut = B.CUT[]
    @assert 0 <= cut <= prefix <= exact
    output = M.Output(length(data))
    args = (f.upper,columns,order,sx,sy,c.diagonal,f.column_order,prefix,output)
    trial = copy(data)
    M.reference!(mode,trial,args...)
    expected = M.snapshot(output)
    ref_alloc = @allocated M.reference!(mode,copyto!(trial,data),args...)
    fused = measure!(M.fused!,mode,trial,data,expected,args)
    # This run preserves the unscaled values of the deferred slots in trial.
    # Count bitwise zeros after the rest of U has applied its scatter.
    zero_pairs = 0
    for j in 1:prefix
        v = trial[order.order[j]]
        zero_pairs += iszero(P.firstlane(v)) & iszero(P.secondlane(v))
    end
    rebuild = rebuild_times(f,columns,order,c.diagonal,exact)
    push!(SAMPLES,Dict("call"=>call,"age"=>length(f.updates),"columns"=>length(columns),
        "exact_prefix"=>exact,"prefix"=>prefix,"cut"=>cut,"zero_pairs"=>zero_pairs,
        "reference_allocation_bytes"=>ref_alloc,"fused"=>fused,"rebuild"=>rebuild))
    return nothing
end

end
