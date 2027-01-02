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
include("kernel.jl")
const MODE=Ref(1)
solve!(out,x,f,c,o,e)=candidate!(out,x,f,c,o,e,Val(MODE[]))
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
    for contiguous in (false,true), n in (1,9,65,257), p in unique([1,min(8,n),max(1,n÷2),n])
        ids=contiguous ? collect(1:n) : randperm(rng,n)
        o=JS.UpperRowOrder(ids,invperm(ids))
        u=[JS.PackedUpperColumn(JS.UpperRowIndices(ids[(j<=p ? j : max(1,j-4)):j],o),
                 j<=p ? [rand(rng,(-1.,1.,3.,-4.))] : [randn(rng,min(4,j-1)); -2.0]) for j in 1:n]
        rows=JS.TriangularRowCache(Float64,n)
        cols=rows.active_upper
        append!(cols,1:n)
        rows.upper_dirty=false
        f=Fixture(zeros(n),rows,u,[1,2],contiguous ? collect(1:n) : randperm(rng,n))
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
            for d in (0.,-0.,NaN,Inf)
                j=ids[cld(p,2)]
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
            c.valid=false
            @test direct_ok(similar(f.work),f.work,f,cols,o)==!CHECK_ONLY
            @test !direct_ok(f.work,f.work,f,cols,o)
            check!(zeros(n),true,0)
            check!([1.0;zeros(n-1)],true,0)
            @test !direct_ok(view(f.work,:),f.work,f,cols,o)
            check!(fill(-0.0,n),false,0)
            if n>1
                popfirst!(cols)
                check!(randn(rng,n),false,0)
                pushfirst!(cols,1)
            end
            c.valid=true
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
@testset "Single U, grouped checks and uncached physical columns" begin
    for arm in 1:ARMS-1
        MODE[]=arm
        test!()
    end
    if AdaptiveFtran.AUDIT
        @test AdaptiveFtran.COUNTS["upper_exact_rhs"]>0
    elseif AdaptiveStages.WORK
        @test AdaptiveFtran.COUNTS["upper_single_calls"]>0
    end
end

@noinline scalar_divide(x,d)=x/d
@testset "Signed zero, finite nonzero and subnormal checks" begin
    for d in (0.,-0.,NaN,Inf,-Inf,1.,-1.,2.,-3.,nextfloat(0.),-nextfloat(0.),floatmin(),floatmax(),-floatmax())
        @test valid(d)==(!iszero(d)&&isfinite(d))
        valid(d) || continue
        for x in (0.,-0.,1.,-1.,NaN,Inf,-Inf,floatmax(),-nextfloat(0.)), k in 2:4
            got=divide4(x,-x,x,-x,d,d,-d,-d,Val(k))
            @test reinterpret(UInt64,[got...])==reinterpret(UInt64,scalar_divide.([x,-x,x,-x],[d,d,-d,-d]))
        end
    end
end
