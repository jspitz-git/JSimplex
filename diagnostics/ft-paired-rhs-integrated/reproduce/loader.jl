include(joinpath(pwd(),"diagnostics/ft-paired-lower-integrated/reproduce/loader.jl"))

module RhsIntegration
const Previous = Main.LowerIntegration
const KERNEL = joinpath(@__DIR__,"rhs.jl")
const CHECKS = Ref(0)

# Only the medium prefix worker inserts this check. Evaluate the original
# expressions separately, including the sign of each zero in both lanes.
function check!(data,base,a,b,flags)
    P = Main.PackedPair
    A = Main.AdaptiveFtran
    gx=true; gy=true; nx=0; ny=0
    for row in eachindex(data)
        j=base.row_order[row]
        if base.divide_scaling
            x=a[j]/base.scaling[j]
            y=b[j]/base.scaling[j]
        else
            x=a[j]*base.scaling[j]
            y=b[j]*base.scaling[j]
        end
        @assert reinterpret(UInt64,P.firstlane(data[row])) == reinterpret(UInt64,x)
        @assert reinterpret(UInt64,P.secondlane(data[row])) == reinterpret(UInt64,y)
        gx &= A.seed_safe(x); gy &= A.seed_safe(y)
        nx += !iszero(x); ny += !iszero(y)
    end
    @assert (gx,gy,nx,ny) === flags
    Main.PairedFusionPrefix.ACTIVE[] && (CHECKS[] += 1)
    return nothing
end

function patch(kernel)
    body = kernel.args[end].args
    i = only(findall(==(:(gx=true)),body))
    j = only(findall(x->Meta.isexpr(x,:(=)) && x.args[1] === :lower_ok,body))
    @assert i < j
    original = Expr(:block,body[i:j-1]...)
    fast = :(begin
        gx,gy,nx,ny = Main.PairedRhs.prepare!(lower_data,base,a,b)
    end)
    if isdefined(Main,:PairedFusionPrefix)
        push!(fast.args,:(Main.RhsIntegration.check!(lower_data,base,a,b,(gx,gy,nx,ny))))
    end
    choice = :(Main.PairedRhs.eligible(mode,lower_data,a,b))
    splice!(body,i:j-1,[Expr(:if,choice,fast,original)])
    return kernel
end

function map_fusion(ex)
    Meta.isexpr(ex,:module) && ex.args[2] === :PairedUpperFusion || return ex
    body = Previous.map_fusion(ex).args[end].args
    install = only(x for x in body if Meta.isexpr(x,:function) && x.args[1] == :(install!()))
    steps = install.args[end].args
    i = only(findall(==(:(Core.eval(P,kernel))),steps))
    @assert steps[i-1] == :(kernel = Main.LowerIntegration.patch(kernel))
    insert!(steps,i,:(kernel = Main.RhsIntegration.patch(kernel)))
    return ex
end

function worker(ex)
    ex = Previous.worker(ex)
    if Meta.isexpr(ex,:function) && ex.args[1] == :(main())
        body = ex.args[end].args
        i = findlast(==(:(persist(OUTPUT, d))),body)
        insert!(body,i,quote
            d["paired_rhs_bits"] = Main.PairedFusionIntegration.INSTALLED[]
            d["paired_rhs_checks"] = Main.RhsIntegration.CHECKS[]
        end)
    end
    return ex
end

function map_loader(ex)
    Meta.isexpr(ex,:module) && ex.args[2] === :PairedFusionIntegration || return ex
    body = Previous.map_loader(ex).args[end].args
    method(sig) = only(x for x in body if Meta.isexpr(x,:function) && x.args[1] == sig).args[end].args
    install = method(:(install!()))
    i = only(findall(==(:(Base.include(Main.LowerIntegration.map_fusion, Main, SOURCE))),install))
    install[i] = :(Base.include(Main.RhsIntegration.map_fusion, Main, SOURCE))
    insert!(install,i,:(Base.include(Main, Main.RhsIntegration.KERNEL)))
    steps = method(:(worker(ex)))
    @assert last(steps) == :(return Main.LowerIntegration.worker(ex))
    steps[end] = :(return Main.RhsIntegration.worker(ex))
    return ex
end

function entry(ex)
    if ex == :(include("fusion-loader.jl"))
        path = joinpath(Main.SwapBoundaryIntegration.PREVIOUS,"fusion-loader.jl")
        return :(Base.include(Main.RhsIntegration.map_loader, Main, $path))
    end
    return Previous.entry(ex)
end
end
