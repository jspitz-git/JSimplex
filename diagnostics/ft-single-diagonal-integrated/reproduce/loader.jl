include(joinpath(pwd(),"diagnostics/ft-paired-permutation-reuse8-integrated/reproduce/loader.jl"))

module SingleDiagonalIntegration
const Previous = Main.Reuse8Integration
const INSTALLED = Ref(false)
const CHECKS = Ref(0)
const USED = Ref(0)
include("diagonal.jl")

# Only the medium prefix audit takes a second solve on a private copy.
function checked!(x,f,columns,order,sparse)
    Main.PairedFusionPrefix.ACTIVE[] || return solve!(x,f,columns,order,sparse)
    expected = copy(x)
    Main.AdaptiveFtran.upper!(expected,nothing,f,columns,order,sparse)
    USED[] += ready_prefix(f,columns,order,x)>0
    solve!(x,f,columns,order,sparse)
    @assert reinterpret(UInt64,x)==reinterpret(UInt64,expected)
    CHECKS[] += 1
    x
end

function patch(ex,oracle)
    @assert ex.args[1].args[1] === :_finish_triangular_forward!
    old = :(Main.AdaptiveFtran.upper!(factor.work,nothing,factor,af_columns,order,af_safe))
    new = oracle ? :(Main.SingleDiagonalIntegration.checked!(factor.work,factor,af_columns,order,af_safe)) :
                   :(Main.SingleDiagonalIntegration.solve!(factor.work,factor,af_columns,order,af_safe))
    Main.SparseElimination.replace_checked(ex,old,new)
end

# Reuse the installed adaptive transform for the physical single-RHS finish.
# Leave its saved fallback, the forward driver and the paired dispatcher intact.
function finish_loader(path,oracle)
    defs = Meta.parseall(read(path,String)).args
    load = only(x for x in defs if Meta.isexpr(x,:function) && x.args[1]==:(install_adaptive!()))
    body = load.args[end].args
    sites = findall(==(:(Core.eval(JS,Meta.parse(s)))),body)
    @assert length(sites)==2
    body = body[sites[1]+1:sites[2]-1]
    deleteat!(body,only(findall(==(:(af_save(s,:_af_saved_finish!,JS))),body)))
    push!(body, :(Core.eval(JS,Main.SingleDiagonalIntegration.patch(Meta.parse(s),$oracle))))
    Expr(:function,:(install_single_diagonal!()),Expr(:block,body...))
end

function install!()
    Main.PairedFusionIntegration.INSTALLED[] || return
    Main.LOWER_PROOF_VERSION=="arrays" || return
    Core.eval(Main,finish_loader(Main.LOWER_PROOF_FILE,isdefined(Main,:PairedFusionPrefix)))
    Base.invokelatest(() -> Main.install_single_diagonal!())
    INSTALLED[] = true
end

function worker(ex)
    if Meta.isexpr(ex,:function) && ex.args[1]==:(main())
        body = ex.args[end].args
        i = findlast(==(:(persist(OUTPUT,d))),body)
        insert!(body,i,quote
            d["single_upper_diagonal"] = Main.SingleDiagonalIntegration.INSTALLED[]
            d["single_upper_checks"] = Main.SingleDiagonalIntegration.CHECKS[]
            d["single_upper_prefix_uses"] = Main.SingleDiagonalIntegration.USED[]
        end)
    elseif Meta.isexpr(ex,:try) && occursin("invokelatest(main)",string(ex.args[1]))
        body = ex.args[1].args
        i = only(findall(==(:(Main.PairedFusionIntegration.install!())),body))
        insert!(body,i+1,:(Main.SingleDiagonalIntegration.install!()))
    end
    ex
end

function map_loader(ex)
    ex = Previous.map_loader(ex)
    Meta.isexpr(ex,:module) && ex.args[2]===:PairedFusionIntegration || return ex
    method = only(x for x in ex.args[end].args if Meta.isexpr(x,:function) && x.args[1]==:(worker(ex)))
    body = method.args[end].args
    @assert last(body)==:(return Main.Reuse8Integration.worker(ex))
    body[end]=:(return Main.SingleDiagonalIntegration.worker(Main.Reuse8Integration.worker(ex)))
    ex
end

function entry(ex)
    if ex==:(include("fusion-loader.jl"))
        path=joinpath(Main.SwapBoundaryIntegration.PREVIOUS,"fusion-loader.jl")
        return :(Base.include(Main.SingleDiagonalIntegration.map_loader,Main,$path))
    end
    Previous.entry(ex)
end
end
