using Test, Random
const H=joinpath(pwd(),"diagnostics/ft-ftran-history-integrated/reproduce")
import JSimplex as JS
module PackedPair end
module PairedUpperKernel end
module PairedUpperFusion
const PREFIX=Ref(0)
end
include(joinpath(H,"stages.jl"))
Core.eval(Main,only(x for x in Meta.parseall(read(joinpath(H,"adaptive.jl"),String)).args if Meta.isexpr(x,:module) && x.args[2]==:AdaptiveFtran))
include(joinpath(pwd(),"diagnostics/ft-paired-upper-singleton-cache-integrated/reproduce/cache.jl"))
module SingleDiagonalIntegration
include(joinpath(pwd(),"diagnostics/ft-single-diagonal-integrated/reproduce/diagonal.jl"))
end
module SingleOutputIntegration
include(joinpath(pwd(),"diagnostics/ft-single-output-fusion-integrated/reproduce/fusion.jl"))
end
include(joinpath(pwd(),"diagnostics/ft-paired-upper-adaptive-spans-integrated/reproduce/output.jl"))
include(joinpath(pwd(),"diagnostics/ft-paired-upper-lookahead-integrated/reproduce/lookahead.jl"))
module SingleTailIntegration
include(joinpath(pwd(),"diagnostics/ft-single-upper-tail-integrated/reproduce/span16x4.jl"))
end
include("block4.jl")
reference!(args...)=SingleTailIntegration.solve!(args...)
const CHECK_ONLY=AdaptiveFtran.AUDIT || AdaptiveStages.WORK
mutable struct Fixture
    work::Vector{Float64}
    row_cache::JS.TriangularRowCache{Float64}
    upper::Vector{JS.PackedUpperColumn{Float64,JS.UpperRowIndices}}
    updates::Vector{Int}
    column_order::Vector{Int}
end
function test!()
    rng=Xoshiro(240)
    for layout in (:random,:identity,:rotated), n in (1,9,65,257), p in unique([1,min(7,n),min(8,n),max(1,n÷2),n])
        ids=layout===:random ? randperm(rng,n) : circshift(collect(1:n),layout===:rotated ? 11 : 0)
        dest=layout===:random ? randperm(rng,n) : circshift(collect(1:n),layout===:rotated ? 21 : 0)
        o=JS.UpperRowOrder(ids,invperm(ids))
        u=[JS.PackedUpperColumn(JS.UpperRowIndices(ids[(j<=p ? j : max(1,j-4)):j],o),
                 j<=p ? [rand(rng,(-1.,1.,3.,-4.))] : [randn(rng,min(4,j-1)); -2.0]) for j in 1:n]
        rows=JS.TriangularRowCache(Float64,n)
        cols=rows.active_upper
        append!(cols,1:n)
        rows.upper_dirty=false
        f=Fixture(zeros(n),rows,u,[1,2],dest)
        c=PairedSingletonCache.CACHE
        PairedUpperFusion.PREFIX[]=p
        @test PairedSingletonCache.prepare!(f,cols,o,f.work)
        # Keep the boxed order alive during this fixture. Expired ownership
        # and a mismatched order are exercised explicitly below.
        SpanController.WINDOW.enabled=true
        SpanOutput.META.age=-2
        SpanOutput.maintain!(SpanOutput.META,f,o)
        @test available(f,o)
        @test SpanOutput.matches(SpanOutput.META.spans,o.order,f.column_order)
        owner=c.order.value
        other=SpanOutput.META.order.value
        GC.@preserve owner other begin
            original_spans=copy(SpanOutput.META.spans)
            function check!(x,enabled,expect)
                # Exercise the actual sparse eligibility when an oracle is active.
                enabled &= all(AdaptiveFtran.seed_safe,x)
                copyto!(f.work,x)
                expected=copy(x)
                AdaptiveFtran.upper!(expected,nothing,f,cols,o,enabled)
                @test ready_prefix(f,cols,o,f.work)==(CHECK_ONLY ? 0 : expect)
                saved=copy(c.diagonal)
                want=similar(expected)
                for k in 1:n
                    want[f.column_order[k]]=expected[o.order[k]]
                end
                out=similar(want)
                @test solve!(out,f.work,f,cols,o,enabled)===out
                @test reinterpret(UInt64,want)==reinterpret(UInt64,out)
                @test reinterpret(UInt64,expected)==reinterpret(UInt64,f.work)
                @test isequal(saved,c.diagonal)
                @test isequal(SpanOutput.META.spans,original_spans)
            end
            x=randn(rng,n)
            copyto!(f.work,x)
            reference!(f.work,f.work,f,cols,o,false)
            alias_result=copy(f.work)
            copyto!(f.work,x)
            solve!(f.work,f.work,f,cols,o,false)
            @test reinterpret(UInt64,f.work)==reinterpret(UInt64,alias_result)
            # A view and an output overlapping the diagonal buffer must finish
            # every division before writing the first output element.
            copyto!(f.work,x)
            expected=similar(x)
            reference!(expected,f.work,f,cols,o,false)
            saved=copy(c.diagonal)
            for out in (view(similar(x),:),c.diagonal)
                copyto!(f.work,x)
                @test solve!(out,f.work,f,cols,o,false)===out
                @test reinterpret(UInt64,out)==reinterpret(UInt64,expected)
                copyto!(c.diagonal,saved)
            end
            for sparse in (false,true)
                for x in (randn(rng,n),zeros(n),fill(-0.0,n),fill(nextfloat(0.),n),[1.0;zeros(n-1)])
                    check!(x,sparse,p)
                end
            end
            SpanOutput.META.age-=1
            @test !available(f,o)
            check!(randn(rng,n),false,p)
            SpanOutput.META.age+=1
            for key in (:order,:destination)
                savedref=getfield(SpanOutput.META,key)
                setfield!(SpanOutput.META,key,WeakRef(nothing))
                @test !available(f,o)
                check!(randn(rng,n),false,p)
                setfield!(SpanOutput.META,key,savedref)
            end
            SpanController.WINDOW.enabled=false
            @test !available(f,o)
            check!(randn(rng,n),false,p)
            SpanController.WINDOW.enabled=true
            if n>p+1
                col=u[end]
                ids0=copy(col.indices.ids)
                col.indices.ids[1]=col.indices.ids[2]
                check!(randn(rng,n),false,p)
                copyto!(col.indices.ids,ids0)
            end
            for value in (NaN,Inf,-Inf)
                check!(fill(value,n),false,p)
            end
            for pos in unique([1,cld(p,2),p]), d in (0.,-0.,NaN,Inf,-Inf)
                j=ids[pos]
                old=c.diagonal[j];c.diagonal[j]=d
                check!(randn(rng,n),false,p)
                c.diagonal[j]=old
            end
            for (object,key,value) in ((c,:valid,false),(c,:pending,true),(c,:age,-1),
                (c,:upper,WeakRef(nothing)),(c,:order,WeakRef(nothing)),(c,:factor,WeakRef(nothing)),
                (c,:diagonal,Float64[]),(rows,:upper_dirty,true),(rows,:upper_prefix_safe,false))
                old=getfield(object,key)
                setfield!(object,key,value)
                check!(randn(rng,n),false,0)
                setfield!(object,key,old)
            end
            for q in (0,-1,n+1)
                PairedUpperFusion.PREFIX[]=q
                check!(randn(rng,n),false,0)
            end
            PairedUpperFusion.PREFIX[]=p
            @test ready_prefix(f,copy(cols),o,f.work)==0
            @test ready_prefix(f,cols,o,copy(f.work))==0
            @test ready_prefix(f,cols,o,zeros(Float32,n))==0
            @test ready_prefix(f,cols,JS.UpperRowOrder(n),f.work)==0
            original=c.diagonal
            c.diagonal=f.work
            @test ready_prefix(f,cols,o,f.work)==0
            c.diagonal=original
            pop!(cols)
            @test ready_prefix(f,cols,o,f.work)==0
            push!(cols,n)
        end
    end
end
@testset "Single U block4, span ownership, diagonal checks and fallback" begin
    test!()
    if AdaptiveFtran.AUDIT
        @test AdaptiveFtran.COUNTS["upper_exact_rhs"]>0
    elseif AdaptiveStages.WORK
        @test AdaptiveFtran.COUNTS["upper_single_calls"]>0
    end
end

@testset "Scatter remainders and exceptional column layout" begin
    # Compare against the original loop also when the diagonal is not last.
    for count in 0:11, layout in (:last,:first,:none,:extra_value)
        ids=[mod1(i,3) for i in 1:count]
        layout===:first && pushfirst!(ids,4)
        layout in (:last,:extra_value) && push!(ids,4)
        values=[(-1.0)^i/(1+i) for i in eachindex(ids)]
        layout===:extra_value && push!(values,2.0)
        col=(indices=(ids=ids,),values=values)
        x=[0.1,-0.0,1.0,3.0]
        expected=copy(x)
        AdaptiveStages.scatter!(expected,col,4,0.3)
        SingleTailIntegration.scatter4!(x,col,4,0.3)
        @test reinterpret(UInt64,x)==reinterpret(UInt64,expected)
    end
end

@noinline scalar_divide(x,d)=x/d
@testset "Float64 validity and signed results" begin
    rng=Xoshiro(240)
    for bits in (0x0000000000000000,0x0000000000000001,0x000fffffffffffff,
                 0x0010000000000000,0x7fefffffffffffff,0x7ff0000000000000,
                 0x7ff0000000000001,0x7ff8000000000000,0x7fffffffffffffff),
        sign in (UInt64(0),0x8000000000000000)
        d=reinterpret(Float64,bits|sign)
        @test valid(d)==(!iszero(d)&&isfinite(d))
    end
    for _ in 1:4096
        d=reinterpret(Float64,rand(rng,UInt64))
        @test valid(d)==(!iszero(d)&&isfinite(d))
    end
    for d in (1.,-1.,2.,-3.,nextfloat(0.),-nextfloat(0.),floatmin(),floatmax(),-floatmax()),
        x in (0.,-0.,1.,-1.,NaN,Inf,-Inf,floatmax(),-nextfloat(0.))
        got=divide4(x,-x,x,-x,d,d,-d,-d)
        expected=scalar_divide.([x,-x,x,-x],[d,d,-d,-d])
        @test reinterpret(UInt64,[got...])==reinterpret(UInt64,expected)
    end
end

@testset "Every restart position, partial spans and scalar remainders" begin
    n=48
    dest=circshift(collect(1:n),-7)
    o=JS.UpperRowOrder(circshift(collect(1:n),-3),circshift(collect(1:n),3))
    spans=SpanOutput.Span[]
    SpanOutput.rebuild!(spans,o.order,dest)
    @test SpanOutput.matches(spans,o.order,dest)
    data=repeat([1.0, -0.0, 0.0, -1.0, nextfloat(0.0), -nextfloat(0.0)],8)
    for p in (7,8,9,10,11,12,15,16,17,41,46,48), bad in 0:p, d in (0.,-0.,NaN,Inf,-Inf)
        cache=repeat([-2., 3., -1., 1.],12)
        bad==0 || (cache[o.order[bad]]=d)
        x=copy(data)
        out=fill(123.0,n)
        expected=copy(x)
        target=copy(out)
        for j in p:-1:bad+1
            id=o.order[j]
            expected[id]=scalar_divide(data[id],cache[id])
            target[dest[j]]=expected[id]
        end
        @test blocks!(out,x,dest,o,cache,p,spans)==bad
        @test reinterpret(UInt64,x)==reinterpret(UInt64,expected)
        @test reinterpret(UInt64,out)==reinterpret(UInt64,target)
    end
end
