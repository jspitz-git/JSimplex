module TailProbe
include("kernel.jl")

const JS = Main.JS
const FIXTURES = Ref(0)
same(a,b) = reinterpret(UInt64,a) == reinterpret(UInt64,b)

function fixtures!()
    order = JS.UpperRowOrder(4)
    other = JS.UpperRowOrder([1,2,4,3], [1,2,4,3])
    col(ids, vals, map=order) =
        JS.PackedUpperColumn{Float64}(JS.UpperRowIndices(ids,map),vals)
    mode = Val(false)
    for upper in (
        [col([1],[-1.]),col([1,2],[0.,2.]),col([2,3],[2.,-3.]),col([3,4],[-1.,4.])],
        [col([1],[-1.]),col([2],[2.]),col([2,3],[2.,-3.]),col([4],[4.],other)],
        [col(Int[],Float64[]),col([2],[Inf]),col([2],[-0.]),col([3,4],[0.,-1.])],
        [col([1],[-1.]),col([1,2],[0.,2.]),col([1,2,3],[-1.,2.,-3.]),col([1,2,3,4],[2.,4.,-1.,4.])]
    ), sx in (false,true), sy in (false,true), prefix in (0,1,4)
        seed = [P.pack(-0.,0.),P.pack(0.,nextfloat(0.)),P.pack(2.,-2.),P.pack(-1.,0.0)]
        cache = [K.singleton(upper[i],i,order) for i in 1:4]
        want = copy(seed)
        O.physical!(mode,want,upper,prefix+1:4,order,sx,sy)
        for i in (5,)
            trial = copy(seed)
            tail!(Val(i),trial,mode,upper,collect(1:4),order,sx,sy,cache,prefix)
            @assert same(trial,want)
            FIXTURES[] += 1
        end
    end
end

function compare!(saved,mode,f,columns,order,sx,sy,prefix,result)
    saved === nothing && return nothing
    expected = F.Output(ntuple(_ -> similar(result.out),4)...)
    F.original_fused!(mode,saved,f.upper,columns,order,sx,sy,K.CACHE.diagonal,f.column_order,prefix,expected)
    for name in fieldnames(F.Output)
        @assert same(getfield(expected,name),getfield(result,name))
    end
    Main.TailWorker.CHECKS[] += 1
    return nothing
end
end
