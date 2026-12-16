using Test
module JS
# Count calls to the original slow path and give absent diagonals a sentinel.
const lookups = Ref(0)
function _upper_diagonal(col,j)
    lookups[] += 1
    k = findfirst(==(col.indices.order.order[j]),col.indices.ids)
    return isnothing(k) ? -1.0 : col.values[k]
end
end
module AdaptiveFtran end
include(joinpath(pwd(),"diagnostics/ft-ftran-history-integrated/reproduce/paired.jl"))
include(joinpath(pwd(),"diagnostics/ft-paired-upper-diagonal-integrated/reproduce/kernel.jl"))
include(joinpath(pwd(),"diagnostics/ft-paired-upper-tail-integrated/reproduce/tail.jl"))
include("lookahead.jl")
const P = PackedPair
const T = PairedUpperLookahead

function cases()
    order = (;order=[2,4,1,3,6,5])
    other = deepcopy(order)
    col(ids,values,map=order) = (;indices=(;ids,order=map),values)
    canonical = [col([2],[-1.]),col([2,4],[0.2,2.]),col([2,4,1],[0.,-0.,3.]),
                 col([2,4,1,3],[2.,-3.,nextfloat(0.),4.]),
                 col([4,4,2,1,6],[1.,2.,-2.,3.,5.]),
                 col([2,4,1,3,6,5],[1.,-2.,3.,-4.,5.,-6.])]
    alternative = copy(canonical)
    alternative[2] = col(Int[],Float64[])
    alternative[3] = col([2,1,4],[1.,2.,3.])
    alternative[4] = col([4,3],[-1.,4.],other)
    for upper in (canonical,alternative), prefix in (0,1,2,4,5,6), sx in (false,true), sy in (false,true),
        rhs in ((-0.,1.5),(1.5,0.),(-0.,0.),(nextfloat(0.),-2.0))
        data = [P.pack(i/3,-Float64(i)) for i in 1:6]
        data[5] = P.pack(rhs...)
        trial = copy(data)
        columns = collect(1:6)
        PairedUpperKernel.physical!(Val(false),data,upper,view(columns,prefix+1:6),order,sx,sy)
        JS.lookups[] = 0
        T.tail!(trial,Val(false),upper,columns,order,sx,sy,prefix)
        @test JS.lookups[] == (upper === alternative ? count(>(prefix),2:4) : 0)
        @test reinterpret(UInt64,trial) == reinterpret(UInt64,data)
        @test (@allocated T.tail!(trial,Val(false),upper,columns,order,sx,sy,prefix)) == 0
    end
end
@testset "Paired tail, even and odd counts, repeated targets, skips and physical fallback" cases()

using Random
@testset "Permuted triangular solves with sparse and dense columns" begin
    rng = MersenneTwister(240)
    for n in (17,64,127), dense in (false,true)
        order = (;order=randperm(rng,n))
        upper = map(1:n) do j
            rows = dense ? collect(1:j-1) : findall(rand(rng,j-1) .< 0.1)
            ids = order.order[push!(rows,j)]
            values = randn(rng,length(ids))
            values[end] = isodd(j) ? -1.0 : 2.0
            (;indices=(;ids,order),values)
        end
        for sx in (false,true), sy in (false,true), prefix in (1,n÷2,n-1)
            data = [P.pack(rand(rng,Bool) ? -0.0 : randn(rng),rand(rng,Bool) ? 0.0 : randn(rng)) for _ in 1:n]
            trial = copy(data)
            columns = collect(1:n)
            PairedUpperKernel.physical!(Val(false),data,upper,view(columns,prefix+1:n),order,sx,sy)
            T.tail!(trial,Val(false),upper,columns,order,sx,sy,prefix)
            @test reinterpret(UInt64,trial) == reinterpret(UInt64,data)
        end
    end
end

using InteractiveUtils
function boundary()
    n = 23
    order = (;order=collect(1:n))
    upper = map(1:n) do j
        # The first column read ahead at distance 16 can itself be empty.
        ids = j == 4 ? Int[] : [fill(1,min(j-1,11));j]
        (;indices=(;ids,order),values=[(-1.)^k/k for k in eachindex(ids)])
    end
    columns = collect(1:n)
    for remaining in (15,16,17,18,19,20,21,22,23)
        prefix = n-remaining
        columns[1:prefix] .= 0  # must never be dereferenced, even for a hint
        columns[prefix+1:end] .= prefix+1:n
        data = [P.pack(i/3,-Float64(i)) for i in 1:n]
        trial = copy(data)
        PairedUpperTail.tail!(data,Val(false),upper,columns,order,false,false,prefix)
        JS.lookups[] = 0
        args = (trial,Val(false),upper,columns,order,false,false,prefix)
        T.tail!(args...)
        @test JS.lookups[] == Int(prefix < 4)
        @test reinterpret(UInt64,trial) == reinterpret(UInt64,data)
        @test (@allocated T.tail!(args...)) == 0
        if remaining == 17
            asm = sprint(io -> code_native(io,T.tail!,typeof(args)))
            hints = count(r"\bprfm\b"i,asm)
            @test (Sys.ARCH === :aarch64 && Sys.WORD_SIZE == 64) ? hints >= 2 : hints == 0
        end
    end
end
@testset "Prefetch distance and certified prefix" boundary()
