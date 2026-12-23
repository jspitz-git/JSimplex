if !isdefined(Main,:PermutationIntegration)
    include(joinpath(pwd(),"diagnostics/ft-paired-permutation-integrated/reproduce/loader.jl"))
end

module FixedPermutationIntegration
const Previous = Main.PermutationIntegration
const KERNEL = joinpath(@__DIR__,"fixed.jl")

# Change only the callee in the already guarded fused assignment.
function patch(kernel)
    body=kernel.args[end].args
    branch=only(x for x in body if Meta.isexpr(x,:if) && x.args[1]==:(isnothing(order)))
    fragment=only(x for x in branch.args[end].args if Meta.isexpr(x,:block) && (:(fused_save=false) in x.args))
    guarded=only(x for x in fragment.args if Meta.isexpr(x,:if) && Meta.isexpr(x.args[1],:&&))
    assignment=only(x for x in guarded.args[2].args if Meta.isexpr(x,:(=)))
    call=assignment.args[2]
    @assert call==:(Main.PairedPermutation.permute!(upper_data,lower_data,cache.order,order.order,order.positions,entry.spike))
    call.args[1]=:(Main.PairedPermutationFixed.permute!)
    kernel
end

function map_fusion(ex)
    Meta.isexpr(ex,:module) && ex.args[2] === :PairedUpperFusion || return ex
    body = Previous.map_fusion(ex).args[end].args
    install = only(x for x in body if Meta.isexpr(x,:function) && x.args[1] == :(install!()))
    steps = install.args[end].args
    i = only(findall(==(:(Core.eval(P,kernel))),steps))
    @assert steps[i-1] == :(kernel = Main.PermutationIntegration.patch(kernel))
    insert!(steps,i,:(kernel = Main.FixedPermutationIntegration.patch(kernel)))
    return ex
end

function worker(ex)
    ex = Previous.worker(ex)
    if Meta.isexpr(ex,:function) && ex.args[1] == :(main())
        body = ex.args[end].args
        i = findlast(==(:(persist(OUTPUT, d))),body)
        insert!(body,i,quote
            d["paired_permutation_fixed"] = Main.PairedFusionIntegration.INSTALLED[]
        end)
    end
    return ex
end

function map_loader(ex)
    Meta.isexpr(ex,:module) && ex.args[2] === :PairedFusionIntegration || return ex
    body = Previous.map_loader(ex).args[end].args
    method(sig) = only(x for x in body if Meta.isexpr(x,:function) && x.args[1] == sig).args[end].args
    install = method(:(install!()))
    i = only(findall(==(:(Base.include(Main.PermutationIntegration.map_fusion, Main, SOURCE))),install))
    install[i] = :(Base.include(Main.FixedPermutationIntegration.map_fusion, Main, SOURCE))
    insert!(install,i,:(Base.include(Main, Main.FixedPermutationIntegration.KERNEL)))
    steps = method(:(worker(ex)))
    @assert last(steps) == :(return Main.PermutationIntegration.worker(ex))
    steps[end] = :(return Main.FixedPermutationIntegration.worker(ex))
    return ex
end

function entry(ex)
    if ex == :(include("fusion-loader.jl"))
        path = joinpath(Main.SwapBoundaryIntegration.PREVIOUS,"fusion-loader.jl")
        return :(Base.include(Main.FixedPermutationIntegration.map_loader, Main, $path))
    end
    return Previous.entry(ex)
end
end
