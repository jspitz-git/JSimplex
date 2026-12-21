include(joinpath(pwd(),"diagnostics/ft-paired-rhs-fixed-integrated/reproduce/loader.jl"))

module PostGuardIntegration
const Previous = Main.FixedIntegration
const KERNEL = joinpath(@__DIR__,"post-guard.jl")
const CHECKS = Ref(0)
const USED = Ref(0)

# Only the medium prefix worker computes both versions and counts actual uses.
# The earlier scalar RHS oracle still checks the same outputs independently.
function checked!(data,base,a,b)
    F = Main.PairedRhsPostGuard
    expected = similar(data)
    flags = Previous.checked!(expected,base,a,b)
    got = F.prepare!(data,base,a,b)
    @assert got === flags && reinterpret(UInt64,data) == reinterpret(UInt64,expected)
    if Main.PairedFusionPrefix.ACTIVE[]
        CHECKS[] += 1
        USED[] += F.use_sparse(data,base,a,b)
    end
    return got
end

function patch(kernel)
    if isdefined(Main,:PairedFusionPrefix)
        return Main.SparseElimination.replace_checked(kernel,
            :(Main.FixedIntegration.checked!(lower_data,base,a,b)),
            :(Main.PostGuardIntegration.checked!(lower_data,base,a,b)))
    end
    return Main.SparseElimination.replace_checked(kernel,
        :(Main.PairedRhsFixed.prepare!(lower_data,base,a,b)),
        :(Main.PairedRhsPostGuard.prepare!(lower_data,base,a,b)))
end

function map_fusion(ex)
    Meta.isexpr(ex,:module) && ex.args[2] === :PairedUpperFusion || return ex
    body = Previous.map_fusion(ex).args[end].args
    install = only(x for x in body if Meta.isexpr(x,:function) && x.args[1] == :(install!()))
    steps = install.args[end].args
    i = only(findall(==(:(Core.eval(P,kernel))),steps))
    @assert steps[i-1] == :(kernel = Main.FixedIntegration.patch(kernel))
    insert!(steps,i,:(kernel = Main.PostGuardIntegration.patch(kernel)))
    return ex
end

function worker(ex)
    ex = Previous.worker(ex)
    if Meta.isexpr(ex,:function) && ex.args[1] == :(main())
        body = ex.args[end].args
        i = findlast(==(:(persist(OUTPUT, d))),body)
        insert!(body,i,quote
            d["paired_rhs_post_guard"] = Main.PairedFusionIntegration.INSTALLED[]
            d["paired_rhs_post_guard_checks"] = Main.PostGuardIntegration.CHECKS[]
            d["paired_rhs_post_guard_prefix_uses"] = Main.PostGuardIntegration.USED[]
        end)
    end
    return ex
end

function map_loader(ex)
    Meta.isexpr(ex,:module) && ex.args[2] === :PairedFusionIntegration || return ex
    body = Previous.map_loader(ex).args[end].args
    method(sig) = only(x for x in body if Meta.isexpr(x,:function) && x.args[1] == sig).args[end].args
    install = method(:(install!()))
    i = only(findall(==(:(Base.include(Main.FixedIntegration.map_fusion, Main, SOURCE))),install))
    install[i] = :(Base.include(Main.PostGuardIntegration.map_fusion, Main, SOURCE))
    insert!(install,i,:(Base.include(Main, Main.PostGuardIntegration.KERNEL)))
    steps = method(:(worker(ex)))
    @assert last(steps) == :(return Main.FixedIntegration.worker(ex))
    steps[end] = :(return Main.PostGuardIntegration.worker(ex))
    return ex
end

function entry(ex)
    if ex == :(include("fusion-loader.jl"))
        path = joinpath(Main.SwapBoundaryIntegration.PREVIOUS,"fusion-loader.jl")
        return :(Base.include(Main.PostGuardIntegration.map_loader, Main, $path))
    end
    return Previous.entry(ex)
end
end
