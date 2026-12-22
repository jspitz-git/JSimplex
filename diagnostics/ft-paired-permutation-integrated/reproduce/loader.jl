include(joinpath(pwd(),"diagnostics/ft-paired-rhs-post-guard-integrated/reproduce/loader.jl"))

module PermutationIntegration
const Previous = Main.PostGuardIntegration
const KERNEL = joinpath(@__DIR__,"permutation.jl")
const CHECKS = Ref(0)
const USED = Ref(0)

# The prefix oracle runs before U changes either lane.
function check!(d,s,from,to,entry,flags,fused)
    Main.PairedFusionPrefix.ACTIVE[] || return
    P=Main.PackedPair
    A=Main.AdaptiveFtran
    gx=gy=true
    nx=ny=0
    for i in eachindex(s)
        v=s[from[i]]
        x=P.firstlane(v)
        y=P.secondlane(v)
        dst=d[to[i]]
        @assert reinterpret(UInt64,P.firstlane(dst))==reinterpret(UInt64,x)==reinterpret(UInt64,entry.spike[i])
        @assert reinterpret(UInt64,P.secondlane(dst))==reinterpret(UInt64,y)
        gx &= A.seed_safe(x)
        gy &= A.seed_safe(y)
        nx+=!iszero(x)
        ny+=!iszero(y)
    end
    @assert (gx,gy,nx,ny)===flags
    CHECKS[]+=1
    USED[]+=fused
    nothing
end

function patch(kernel)
    body=kernel.args[end].args
    branch=only(x for x in body if Meta.isexpr(x,:if) && x.args[1]==:(isnothing(order)))
    upper=branch.args[end].args
    i=only(findall(==(:(gx=true)),upper))
    j=only(findall(==(:(JS._save_prepared_spike!(entry,FirstLane(upper_data),order))),upper))
    @assert i<j && count(x->Meta.isexpr(x,:for),upper[i:j-1])==1
    original=Expr(:block,upper[i:j-1]...)
    save=upper[j]
    replacement=quote
        fused_save=false
        if Main.PairedPermutation.eligible(mode,upper_data,lower_data,cache.order,order.order,n) &&
            Main.PairedPermutation.can_fuse(entry,upper_data,lower_data,cache.order,order.order,order.positions)
            gx,gy,nx,ny,fused_save=Main.PairedPermutation.permute!(upper_data,lower_data,cache.order,order.order,
                                        order.positions,entry.spike)
        else
            $original
        end
        if !fused_save
            $save
        end
    end
    if isdefined(Main,:PairedFusionPrefix)
        push!(replacement.args,:(Main.PermutationIntegration.check!(upper_data,lower_data,
            cache.order,order.order,entry,(gx,gy,nx,ny),fused_save)))
    end
    splice!(upper,i:j,[replacement])
    kernel
end

function map_fusion(ex)
    Meta.isexpr(ex,:module) && ex.args[2] === :PairedUpperFusion || return ex
    body = Previous.map_fusion(ex).args[end].args
    install = only(x for x in body if Meta.isexpr(x,:function) && x.args[1] == :(install!()))
    steps = install.args[end].args
    i = only(findall(==(:(Core.eval(P,kernel))),steps))
    @assert steps[i-1] == :(kernel = Main.PostGuardIntegration.patch(kernel))
    insert!(steps,i,:(kernel = Main.PermutationIntegration.patch(kernel)))
    return ex
end

function worker(ex)
    ex = Previous.worker(ex)
    if Meta.isexpr(ex,:function) && ex.args[1] == :(main())
        body = ex.args[end].args
        i = findlast(==(:(persist(OUTPUT, d))),body)
        insert!(body,i,quote
            d["paired_permutation_fused"] = Main.PairedFusionIntegration.INSTALLED[]
            d["paired_permutation_fused_checks"] = Main.PermutationIntegration.CHECKS[]
            d["paired_permutation_fused_prefix_uses"] = Main.PermutationIntegration.USED[]
        end)
    end
    return ex
end

function map_loader(ex)
    Meta.isexpr(ex,:module) && ex.args[2] === :PairedFusionIntegration || return ex
    body = Previous.map_loader(ex).args[end].args
    method(sig) = only(x for x in body if Meta.isexpr(x,:function) && x.args[1] == sig).args[end].args
    install = method(:(install!()))
    i = only(findall(==(:(Base.include(Main.PostGuardIntegration.map_fusion, Main, SOURCE))),install))
    install[i] = :(Base.include(Main.PermutationIntegration.map_fusion, Main, SOURCE))
    insert!(install,i,:(Base.include(Main, Main.PermutationIntegration.KERNEL)))
    steps = method(:(worker(ex)))
    @assert last(steps) == :(return Main.PostGuardIntegration.worker(ex))
    steps[end] = :(return Main.PermutationIntegration.worker(ex))
    return ex
end

function entry(ex)
    if ex == :(include("fusion-loader.jl"))
        path = joinpath(Main.SwapBoundaryIntegration.PREVIOUS,"fusion-loader.jl")
        return :(Base.include(Main.PermutationIntegration.map_loader, Main, $path))
    end
    return Previous.entry(ex)
end
end
