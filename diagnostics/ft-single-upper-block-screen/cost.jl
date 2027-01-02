# Independent of the stored solve timings. Compare warmed U with output.
include("fixtures.jl")

function one!(mode,arm,f,cols,order,sparse,input,expected,out,want)
    copyto!(f.work,input)
    t=time_ns()
    if arm==1
        reference!(out,f.work,f,cols,order,sparse)
    else
        candidate!(out,f.work,f,cols,order,sparse,mode)
    end
    elapsed=Int(time_ns()-t)
    @assert reinterpret(UInt64,f.work)==reinterpret(UInt64,expected)
    @assert reinterpret(UInt64,out)==reinterpret(UInt64,want)
    elapsed
end

function measure(mode)
    @assert !CHECK_ONLY
    n,p=343462,278784
    upper=JS._identity_upper(Float64,n,Val(:stable))
    o=JS._upper_order(upper)
    for j in 1:n
        col=upper[j]
        col.values[1]=isodd(j) ? -1.0 : 1.5
        if j>p
            pushfirst!(col.indices.ids,j-1)
            pushfirst!(col.values,0.25)
        end
    end
    rows=JS.TriangularRowCache(Float64,n)
    cols=rows.active_upper
    append!(cols,1:n)
    rows.upper_dirty=false
    # Rotate fixed-sized blocks to obtain a nontrivial output map with long spans.
    dest=circshift(collect(1:n),4096)
    f=Fixture(zeros(n),rows,upper,[1,2],dest)
    SpanController.WINDOW.enabled=true
    SpanOutput.META.age=-2
    SpanOutput.maintain!(SpanOutput.META,f,o)
    @assert available(f,o) && SpanOutput.matches(SpanOutput.META.spans,o.order,dest)
    other=SpanOutput.META.order.value
    c=PairedSingletonCache.CACHE
    PairedUpperFusion.PREFIX[]=p
    @assert PairedSingletonCache.prepare!(f,cols,o,f.work)
    owner=c.order.value
    @assert all(j -> c.diagonal[o.order[j]]===upper[j].values[end],1:p)
    @assert all(j -> iszero(c.diagonal[o.order[j]]),p+1:n)
    GC.@preserve owner other begin
        for (sparse,valid) in ((true,true),(false,true),(true,false),(false,false))
            @assert available(f,o)
            c.valid=valid
            @assert ready_prefix(f,cols,o,f.work)==(valid ? p : 0)
            input=randn(Xoshiro(240),n)
            if sparse
                for j in eachindex(input)
                    j%1000==0 || (input[j]=0.0)
                end
            end
            expected=copy(input)
            AdaptiveFtran.upper!(expected,nothing,f,cols,o,sparse)
            want=similar(expected)
            out=similar(want)
            for k in 1:n
                want[f.column_order[k]]=expected[o.order[k]]
            end
            for i in 1:4,arm in 1:2
                one!(mode,arm,f,cols,o,sparse,input,expected,out,want)
            end
            copyto!(f.work,input)
            a=@allocated reference!(out,f.work,f,cols,o,sparse)
            copyto!(f.work,input)
            b=@allocated candidate!(out,f.work,f,cols,o,sparse,mode)
            ns=zeros(Int,2,2)
            for i in 1:64
                order=isodd(i) ? (1,2) : (2,1)
                for arm in order
                    ns[arm,order[1]]+=one!(mode,arm,f,cols,o,sparse,input,expected,out,want)
                end
            end
            @assert ready_prefix(f,cols,o,f.work)==(valid ? p : 0)
            println("mode=",mode," sparse=",sparse," valid=",valid," bytes=",(a,b),
                    " AB_us=",ns[:,1]/32000," BA_us=",ns[:,2]/32000,
                    " mean_us=",vec(sum(ns,dims=2))/64000)
        end
    end
end
for arm in 1:ARMS-1
    measure(Val(arm))
    GC.gc()
end
