include(joinpath(pwd(),"diagnostics/ft-paired-rhs-fixed-integrated/reproduce/fixtures.jl"))
include("post-guard.jl")
const Guard = PairedRhsPostGuard

function check_guard!(data,base,a,b,selected)
    ref=similar(data)
    expected=PairedRhs.prepare!(ref,base,a,b)
    @test Guard.use_sparse(data,base,a,b)==(selected && Sys.ARCH===:aarch64 && !A.AUDIT)
    @test Guard.prepare!(data,base,a,b)===expected
    @test reinterpret(UInt64,data)==reinterpret(UInt64,ref)
    @test (@allocated Guard.prepare!(data,base,a,b))==0
end

@testset "Density selector only chooses the loop, including unsampled values" begin
    for n in (32767,32768,32769,343462)
        data=Vector{P.Lane}(undef,n)
        a=zeros(n)
        b=fill(-0.,n)
        base=(;row_order=reverse(collect(1:n)),scaling=ones(n),divide_scaling=false)
        a[1:20].=1.
        b[20]=1.
        b[end]=2.
        check_guard!(data,base,a,b,n>=32768)
        b[32]=nextfloat(0.)
        check_guard!(data,base,a,b,false)
        fill!(a,1.)
        check_guard!(data,base,a,b,false)
    end
end

@testset "Check signs and counts after scaling, even when both products vanish" begin
    n=32768
    data=Vector{P.Lane}(undef,n)
    a=zeros(n)
    b=zeros(n)
    base=(;row_order=reverse(collect(1:n)),scaling=ones(n),divide_scaling=false)
    a[end]=prevfloat(0.)
    base.scaling[end]=0.5
    @test Guard.prepare!(data,base,a,b)===(false,true,0,0)
    @test reinterpret(UInt64,data)[1:2]==[0x8000000000000000,UInt64(0)]
    a[end]=0.
    base.scaling[end]=-1.
    @test Guard.prepare!(data,base,a,b)===(false,false,0,0)
    base.scaling[end]=Inf
    @test Guard.prepare!(data,base,a,b)===(false,false,1,1)
    for k in (1,n÷2,n)
        for x in (0.,-0.,prevfloat(0.),nextfloat(0.),Inf,-Inf,NaN,floatmax())
            a[k]=x
            for scale in (-1.,-0.,0.5,2.,Inf,NaN)
                base.scaling[k]=scale
                check_guard!(data,base,a,b,true)
            end
        end
        j=base.row_order[k]
        for invalid in (0,-1,n+1,typemax(Int),typemin(Int))
            base.row_order[k]=invalid
            @test_throws BoundsError Guard.prepare!(data,base,a,b)
        end
        base.row_order[k]=j
    end
    check_guard!(data,merge(base,(;divide_scaling=true)),a,b,false)
    check_guard!(data,base,view(a,:),b,false)
    check_guard!(data,base,a,view(b,:),false)
    check_guard!(data,merge(base,(;row_order=Int32.(base.row_order),)),a,b,false)
    check_guard!(data,merge(base,(;scaling=view(base.scaling,:))),a,b,false)
    check_guard!(data,base,zeros(n+1),b,false)
    @test_throws BoundsError Guard.prepare!(data,base,a,zeros(n-1))
    @test_throws BoundsError Guard.prepare!(data,base,zeros(n-1),b)
    @test_throws BoundsError Guard.prepare!(data,merge(base,(;scaling=ones(n-1))),a,b)
    @test_throws BoundsError Guard.prepare!(data,merge(base,(;row_order=collect(1:n-1))),a,b)
end
