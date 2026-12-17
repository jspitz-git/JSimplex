module TimedLower

const CANDIDATE = Main.LowerWorker.ARM == "index"
const CHECK = Main.LowerWorker.LIMIT > 0
const MAINT = Ref(UInt64(0))

# Keep the measured kernel unchanged on disk. Time proof lookup and
# index validation/rebuild together, including the existing rebuild clock.
function instrument(ex)
    if Meta.isexpr(ex,:function) && ex.args[1] == :(indexed!(idx,mode,data,L,sx,sy,f))
        body = ex.args[end].args
        i = only(findall(==(:(idx.proof === proof || rebuild!(idx,L,n,proof))),body))
        insert!(body,i+1,:(MAINT[] += time_ns()-setup_start))
        pushfirst!(body,:(setup_start = time_ns()))
    end
    return ex
end
Base.include(instrument,@__MODULE__,joinpath(@__DIR__,"kernel.jl"))

const ACTIVE = Ref(false)
const LIVE = Ref(Index())
const CALLS = Ref(0)
const CHECKS = Ref(0)
const VALID = Ref(0)
const TERMS = Ref(0)
const VISITS = Ref(0)
const LOWER = Ref(UInt64(0))
const FOLLOW = Ref(UInt64(0))
const SAVED = P.Lane[]

function start!()
    # Do not keep a proof, counters or capacity from the warm-up.
    LIVE[] = Index()
    MAINT[] = 0
    ACTIVE[] = true
end

function dispatch!(mode,data,L,sx,sy,ok,f)
    idx = LIVE[]
    if CHECK && ACTIVE[]
        copyto!(resize!(SAVED,length(data)),data)
    end
    start = time_ns()
    if CANDIDATE
        solve!(Val(8),idx,mode,data,L,sx,sy,ok,f)
    else
        P.lower!(mode,data,L,sx,sy)
    end
    elapsed = time_ns()-start
    if ACTIVE[]
        LOWER[] += elapsed
        CALLS[] += 1
        VALID[] += ok
        TERMS[] += length(L.nzval)-length(data)
        VISITS[] += CANDIDATE ? length(idx.cols) : length(data)
        if CHECK
            P.lower!(mode,SAVED,L,sx,sy)
            @assert reinterpret(UInt64,SAVED)==reinterpret(UInt64,data)
            CHECKS[] += 1
        end
    end
    return time_ns()
end

@inline function finish!(stamp)
    ACTIVE[] && (FOLLOW[] += time_ns()-stamp)
    return nothing
end

function report()
    idx = LIVE[]
    return Dict("arm"=>Main.LowerWorker.ARM,"calls"=>CALLS[],"checks"=>CHECKS[],
                "valid"=>VALID[],"terms"=>TERMS[],"visits"=>VISITS[],
                "lower_ns"=>Int(LOWER[]),"follow_ns"=>Int(FOLLOW[]),
                "maintenance_ns"=>Int(MAINT[]),"builds"=>idx.builds,
                "build_ns"=>Int(idx.build_ns),"max_columns"=>idx.maxcols,
                "capacity_bytes"=>sizeof(idx.cols.ref.mem),"fallbacks"=>idx.fallback)
end
end
