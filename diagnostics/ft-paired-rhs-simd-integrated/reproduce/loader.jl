include(joinpath(pwd(),"diagnostics/ft-paired-rhs-integrated/reproduce/loader.jl"))

module SimdIntegration
const Previous = Main.RhsIntegration
const KERNEL = joinpath(@__DIR__,"simd.jl")
const CHECKS = Ref(0)

# Only the medium prefix worker records the number of SIMD calls. The
# inherited oracle still checks the values and flags against scalar arithmetic.
function checked!(data,base,a,b)
    S = Main.PairedRhsSimd
    flags = S.prepare!(data,base,a,b)
    if Main.PairedFusionPrefix.ACTIVE[] && Sys.ARCH === :aarch64 && S.ready(data,base,a,b)
        CHECKS[] += 1
    end
    return flags
end

function patch(kernel)
    replacement = isdefined(Main,:PairedFusionPrefix) ?
        :(Main.SimdIntegration.checked!(lower_data,base,a,b)) :
        :(Main.PairedRhsSimd.prepare!(lower_data,base,a,b))
    return Main.SparseElimination.replace_checked(kernel,
        :(Main.PairedRhs.prepare!(lower_data,base,a,b)), replacement)
end

function map_fusion(ex)
    Meta.isexpr(ex,:module) && ex.args[2] === :PairedUpperFusion || return ex
    body = Previous.map_fusion(ex).args[end].args
    install = only(x for x in body if Meta.isexpr(x,:function) && x.args[1] == :(install!()))
    steps = install.args[end].args
    i = only(findall(==(:(Core.eval(P,kernel))),steps))
    @assert steps[i-1] == :(kernel = Main.RhsIntegration.patch(kernel))
    insert!(steps,i,:(kernel = Main.SimdIntegration.patch(kernel)))
    return ex
end

function worker(ex)
    ex = Previous.worker(ex)
    if Meta.isexpr(ex,:function) && ex.args[1] == :(main())
        body = ex.args[end].args
        i = findlast(==(:(persist(OUTPUT, d))),body)
        insert!(body,i,quote
            d["paired_rhs_simd"] = Main.PairedFusionIntegration.INSTALLED[]
            d["paired_rhs_simd_checks"] = Main.SimdIntegration.CHECKS[]
        end)
    end
    return ex
end

function map_loader(ex)
    Meta.isexpr(ex,:module) && ex.args[2] === :PairedFusionIntegration || return ex
    body = Previous.map_loader(ex).args[end].args
    method(sig) = only(x for x in body if Meta.isexpr(x,:function) && x.args[1] == sig).args[end].args
    install = method(:(install!()))
    i = only(findall(==(:(Base.include(Main.RhsIntegration.map_fusion, Main, SOURCE))),install))
    install[i] = :(Base.include(Main.SimdIntegration.map_fusion, Main, SOURCE))
    insert!(install,i,:(Base.include(Main, Main.SimdIntegration.KERNEL)))
    steps = method(:(worker(ex)))
    @assert last(steps) == :(return Main.RhsIntegration.worker(ex))
    steps[end] = :(return Main.SimdIntegration.worker(ex))
    return ex
end

function entry(ex)
    if ex == :(include("fusion-loader.jl"))
        path = joinpath(Main.SwapBoundaryIntegration.PREVIOUS,"fusion-loader.jl")
        return :(Base.include(Main.SimdIntegration.map_loader, Main, $path))
    end
    return Previous.entry(ex)
end
end
