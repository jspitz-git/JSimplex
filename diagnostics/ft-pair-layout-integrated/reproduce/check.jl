include("load.jl")
include("select-proof.jl")
include("install-layout.jl")
include("restore.jl")
using Test

bits(v)=reinterpret(UInt64,v)
function snapshot(out,s,f)
    pool=f.row_cache.prepared
    prepared=map(pool.entries) do entry
        isnothing(entry.destination) ? nothing :
            (entry.destination===out,copy(bits(entry.spike)),copy(bits(entry.direction)))
    end
    (copy(bits(out)),copy(bits(s.tau)),copy(bits(f.work)),copy(bits(s.work)),
        pool.next,prepared,s.factor_id==objectid(f),s.upper_id==objectid(f.upper),s.age)
end

function run_pair(d,a,b;alias=false, repeats=1)
    f=restore(d);g=restore(d)
    n=length(a)
    s=PairFT.State(n);t=PairFT.State(n)
    x=alias ? copy(a) : zeros(n)
    y=alias ? copy(a) : zeros(n)
    bx=s.packed_before;ax=s.packed_after
    @test bx!==ax
    @test bx!==t.packed_before && ax!==t.packed_after
    @test isempty(bx)&&isempty(ax)
    for _ in 1:repeats
        PairFT.kernel!(x,s,f,alias ? x : a,b)
        PairFT._packed_reference_kernel!(y,t,g,alias ? y : a,b)
        @test snapshot(x,s,f)==snapshot(y,t,g)
        @test s.packed_before===bx && s.packed_after===ax
    end
    @test length(bx)==length(ax)==(alias ? 0 : n)
    @test isempty(t.packed_before)&&isempty(t.packed_after)
    x,s
end

function main()
    output, export_file=ARGS
    passed=false
    entries=TOML.parsefile(export_file)["states"]
    @assert length(entries)==14 && PAIR_LAYOUT_INTERLEAVED
    PairFT.reset!();PackedPair.reset!()
    try
        @testset "integrated interleaved pair" begin
            for entry in entries
                p=entry["canonical"]
                @test bytes2hex(open(sha256,p))==entry["sha"]
                d=deserialize(p)
                x,s=run_pair(d,d.a,d.b;repeats=3)
                @test bits(x)==bits(d.oracle_a)
                @test bits(s.tau)==bits(d.oracle_b)
            end
            d=deserialize(first(entries)["canonical"])
            n=length(d.a)
            signed=zeros(n);signed[1]=-0.0;signed[2]=nextfloat(0.0)
            run_pair(d,signed,zeros(n))
            run_pair(d,d.a,d.b;alias=true)
            @test PackedPair.FallbackCalls[]==1
            @test PackedPair.PackedPairCalls[]==43
            @test PackedPair.MaximumPackedPayload[]==32n
        end
        passed=true
    finally
        persist(output,Dict("passed"=>passed,"stored_states"=>length(entries),
            "paired_rhs_layout"=>PackedPair.report(PAIR_LAYOUT_INTERLEAVED)))
    end
end
Base.invokelatest(main)
