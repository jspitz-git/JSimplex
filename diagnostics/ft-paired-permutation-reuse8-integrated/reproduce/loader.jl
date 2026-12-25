if !isdefined(Main,:FixedPermutationIntegration)
    include(joinpath(pwd(),"diagnostics/ft-paired-permutation-fixed-integrated/reproduce/loader.jl"))
end

module Reuse8Integration
const Previous = Main.FixedPermutationIntegration
const KERNEL = joinpath(@__DIR__,"reuse8.jl")
const USED = Ref(0)

# Redirect the U input only after a successful in-place permutation.
function patch(kernel)
    body=kernel.args[end].args
    branch=only(x for x in body if Meta.isexpr(x,:if) && x.args[1]==:(isnothing(order)))
    fragment=only(x for x in branch.args[end].args if Meta.isexpr(x,:block) && (:(fused_save=false) in x.args))
    guarded=only(x for x in fragment.args if Meta.isexpr(x,:if) && Meta.isexpr(x.args[1],:&&))
    assignment=only(x for x in guarded.args[2].args if Meta.isexpr(x,:(=)))
    @assert assignment==:((gx,gy,nx,ny,fused_save)=Main.PairedPermutationFixed.permute!(upper_data,lower_data,cache.order,order.order,order.positions,entry.spike))
    replacement=quote
        perm_flags,used_scratch=Main.PairedPermutationReuse8.permute!(upper_data,lower_data,cache.order,order.order,order.positions,entry.spike)
        gx,gy,nx,ny,fused_save=perm_flags
        if used_scratch
            upper_data=lower_data
        end
    end
    steps=guarded.args[2].args
    steps[only(findall(x->x===assignment,steps))]=replacement
    if isdefined(Main,:PairedFusionPrefix)
        # Only the prefix oracle needs the unpermuted L result after this call.
        oracle=last(fragment.args)
        @assert oracle==:(Main.PermutationIntegration.check!(upper_data,lower_data,cache.order,order.order,entry,(gx,gy,nx,ny),fused_save))
        oracle.args[3]=:original_lower
        pushfirst!(fragment.args,:(original_lower=copy(lower_data)))
        push!(replacement.args,:(used_scratch && Main.PairedFusionPrefix.ACTIVE[] && (Main.Reuse8Integration.USED[]+=1)))
    end
    kernel
end

function map_fusion(ex)
    Meta.isexpr(ex,:module) && ex.args[2] === :PairedUpperFusion || return ex
    body = Previous.map_fusion(ex).args[end].args
    install = only(x for x in body if Meta.isexpr(x,:function) && x.args[1] == :(install!()))
    steps = install.args[end].args
    i = only(findall(==(:(Core.eval(P,kernel))),steps))
    @assert steps[i-1] == :(kernel = Main.FixedPermutationIntegration.patch(kernel))
    insert!(steps,i,:(kernel = Main.Reuse8Integration.patch(kernel)))
    return ex
end

function worker(ex)
    ex = Previous.worker(ex)
    if Meta.isexpr(ex,:function) && ex.args[1] == :(main())
        body = ex.args[end].args
        i = findlast(==(:(persist(OUTPUT, d))),body)
        insert!(body,i,quote
            d["paired_permutation_reuse8"] = Main.PairedFusionIntegration.INSTALLED[]
            d["paired_permutation_reuse8_prefix_uses"] = Main.Reuse8Integration.USED[]
        end)
    end
    return ex
end

function map_loader(ex)
    Meta.isexpr(ex,:module) && ex.args[2] === :PairedFusionIntegration || return ex
    body = Previous.map_loader(ex).args[end].args
    method(sig) = only(x for x in body if Meta.isexpr(x,:function) && x.args[1] == sig).args[end].args
    install = method(:(install!()))
    i = only(findall(==(:(Base.include(Main.FixedPermutationIntegration.map_fusion, Main, SOURCE))),install))
    install[i] = :(Base.include(Main.Reuse8Integration.map_fusion, Main, SOURCE))
    insert!(install,i,:(Base.include(Main, Main.Reuse8Integration.KERNEL)))
    steps = method(:(worker(ex)))
    @assert last(steps) == :(return Main.FixedPermutationIntegration.worker(ex))
    steps[end] = :(return Main.Reuse8Integration.worker(ex))
    return ex
end

function entry(ex)
    if ex == :(include("fusion-loader.jl"))
        path = joinpath(Main.SwapBoundaryIntegration.PREVIOUS,"fusion-loader.jl")
        return :(Base.include(Main.Reuse8Integration.map_loader, Main, $path))
    end
    return Previous.entry(ex)
end
end
