include(joinpath(pwd(),"diagnostics/ft-single-diagonal-integrated/reproduce/loader.jl"))

module SingleOutputIntegration
const Previous = Main.SingleDiagonalIntegration
const INSTALLED = Ref(false)
include("fusion.jl")

# Preserve the existing single-U oracle and independently check the output map.
# Only the medium prefix audit takes a second solve on a private copy.
function checked!(out,x,f,cols,order,sparse)
    Main.PairedFusionPrefix.ACTIVE[] || return solve!(out,x,f,cols,order,sparse)
    expected = copy(x)
    Main.AdaptiveFtran.upper!(expected,nothing,f,cols,order,sparse)
    @assert isperm(f.column_order)
    Previous.USED[] += ready_prefix(f,cols,order,x)>0
    solve!(out,x,f,cols,order,sparse)
    @assert reinterpret(UInt64,x)==reinterpret(UInt64,expected)
    for j in eachindex(expected)
        @assert reinterpret(UInt64,out[f.column_order[j]])==reinterpret(UInt64,expected[order.order[j]])
    end
    Previous.CHECKS[] += 1
    out
end

function patch(ex,oracle)
    ex = Previous.patch(ex,false)
    branch = only(x for x in ex.args[end].args if Meta.isexpr(x,:if) && x.args[1]==:(isnothing(order)))
    body = branch.args[end].args
    old = :(Main.SingleDiagonalIntegration.solve!(factor.work,factor,af_columns,order,af_safe))
    i = only(findall(==(old),body))
    j = only(findall(x->Meta.isexpr(x,:for) && x.args[1]==:(column=1:n),body))
    @assert i<j && all(x isa LineNumberNode for x in body[i+1:j-1])
    @assert only(x for x in body[j].args[end].args if !(x isa LineNumberNode)) ==
        :(destination[factor.column_order[column]]=factor.work[order.order[column]])
    new = oracle ? :(Main.SingleOutputIntegration.checked!(destination,factor.work,factor,af_columns,order,af_safe)) :
                   :(Main.SingleOutputIntegration.solve!(destination,factor.work,factor,af_columns,order,af_safe))
    splice!(body,i:j,[new])
    ex
end

# Reuse the physical single-RHS transform, including the saved fallback.
function finish_loader(path,oracle)
    method = Previous.finish_loader(path,oracle)
    body = method.args[end].args
    @assert last(body)==:(Core.eval(JS,Main.SingleDiagonalIntegration.patch(Meta.parse(s),$oracle)))
    body[end]=:(Core.eval(JS,Main.SingleOutputIntegration.patch(Meta.parse(s),$oracle)))
    method
end

function install!()
    Main.PairedFusionIntegration.INSTALLED[] || return
    Main.LOWER_PROOF_VERSION=="arrays" || return
    Core.eval(Main,finish_loader(Main.LOWER_PROOF_FILE,isdefined(Main,:PairedFusionPrefix)))
    Base.invokelatest(() -> Main.install_single_diagonal!())
    Previous.INSTALLED[] = true
    INSTALLED[] = true
end

function worker(ex)
    if Meta.isexpr(ex,:function) && ex.args[1]==:(main())
        body = ex.args[end].args
        i = findlast(==(:(persist(OUTPUT,d))),body)
        insert!(body,i,:(d["single_upper_output_fusion"] = Main.SingleOutputIntegration.INSTALLED[]))
    elseif Meta.isexpr(ex,:try) && occursin("invokelatest(main)",string(ex.args[1]))
        body = ex.args[1].args
        i = only(findall(==(:(Main.SingleDiagonalIntegration.install!())),body))
        body[i] = :(Main.SingleOutputIntegration.install!())
    end
    ex
end

function map_loader(ex)
    ex = Previous.map_loader(ex)
    Meta.isexpr(ex,:module) && ex.args[2]===:PairedFusionIntegration || return ex
    method = only(x for x in ex.args[end].args if Meta.isexpr(x,:function) && x.args[1]==:(worker(ex)))
    body = method.args[end].args
    @assert last(body)==:(return Main.SingleDiagonalIntegration.worker(Main.Reuse8Integration.worker(ex)))
    previous = last(body).args[1]
    body[end]=:(return Main.SingleOutputIntegration.worker($previous))
    ex
end

function entry(ex)
    if ex==:(include("fusion-loader.jl"))
        path=joinpath(Main.SwapBoundaryIntegration.PREVIOUS,"fusion-loader.jl")
        return :(Base.include(Main.SingleOutputIntegration.map_loader,Main,$path))
    end
    Previous.entry(ex)
end
end
