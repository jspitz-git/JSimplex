include(joinpath(pwd(),"diagnostics/ft-single-upper-tail-integrated/reproduce/loader.jl"))

module SingleBlockIntegration
const Previous = Main.SingleTailIntegration
const INSTALLED = Ref(false)
const SPANS = Previous.SPANS
include("block4.jl")

# Preserve the existing single-U oracle and independently check the output map.
# Only the medium prefix audit takes a second solve on a private copy.
function checked!(out,x,f,cols,order,sparse)
    Main.PairedFusionPrefix.ACTIVE[] || return solve!(out,x,f,cols,order,sparse)
    # The audit itself allocates. Keep already-live owners reachable across
    # the oracle, without reviving an expired reference or changing a guard.
    diag_owner = Main.PairedSingletonCache.CACHE.order.value
    span_owner = Main.SpanOutput.META.order.value
    GC.@preserve diag_owner span_owner begin
        check_result!(out,x,f,cols,order,sparse)
    end
end

function check_result!(out,x,f,cols,order,sparse)
    expected = copy(x)
    Main.AdaptiveFtran.upper!(expected,nothing,f,cols,order,sparse)
    @assert isperm(f.column_order)
    p = ready_prefix(f,cols,order,x)
    Main.SingleDiagonalIntegration.USED[] += p>0
    if p>0 && available(f,order)
        @assert Main.SpanOutput.matches(Main.SpanOutput.META.spans,order.order,f.column_order)
        SPANS[] += 1
    end
    solve!(out,x,f,cols,order,sparse)
    @assert reinterpret(UInt64,x)==reinterpret(UInt64,expected)
    for j in eachindex(expected)
        @assert reinterpret(UInt64,out[f.column_order[j]])==reinterpret(UInt64,expected[order.order[j]])
    end
    Main.SingleDiagonalIntegration.CHECKS[] += 1
    out
end

function patch(ex,oracle)
    ex = Previous.patch(ex,false)
    old = :(Main.SingleTailIntegration.solve!(destination,factor.work,factor,af_columns,order,af_safe))
    new = oracle ? :(Main.SingleBlockIntegration.checked!(destination,factor.work,factor,af_columns,order,af_safe)) :
                   :(Main.SingleBlockIntegration.solve!(destination,factor.work,factor,af_columns,order,af_safe))
    Main.SparseElimination.replace_checked(ex,old,new)
end

# Reuse the physical single-RHS transform, including the saved fallback.
function finish_loader(path,oracle)
    method = Previous.finish_loader(path,oracle)
    body = method.args[end].args
    @assert last(body)==:(Core.eval(JS,Main.SingleTailIntegration.patch(Meta.parse(s),$oracle)))
    body[end]=:(Core.eval(JS,Main.SingleBlockIntegration.patch(Meta.parse(s),$oracle)))
    method
end

function install!()
    Main.PairedFusionIntegration.INSTALLED[] || return
    Main.LOWER_PROOF_VERSION=="arrays" || return
    Core.eval(Main,finish_loader(Main.LOWER_PROOF_FILE,isdefined(Main,:PairedFusionPrefix)))
    Base.invokelatest(() -> Main.install_single_diagonal!())
    Main.SingleDiagonalIntegration.INSTALLED[] = true
    Main.SingleOutputIntegration.INSTALLED[] = true
    Previous.INSTALLED[] = true
    INSTALLED[] = true
end

function worker(ex)
    if Meta.isexpr(ex,:function) && ex.args[1]==:(main())
        body = ex.args[end].args
        i = findlast(==(:(persist(OUTPUT,d))),body)
        insert!(body,i,:(d["single_upper_block4"] = Main.SingleBlockIntegration.INSTALLED[]))
    elseif Meta.isexpr(ex,:try) && occursin("invokelatest(main)",string(ex.args[1]))
        body = ex.args[1].args
        i = only(findall(==(:(Main.SingleTailIntegration.install!())),body))
        body[i] = :(Main.SingleBlockIntegration.install!())
    end
    ex
end

function map_loader(ex)
    ex = Previous.map_loader(ex)
    Meta.isexpr(ex,:module) && ex.args[2]===:PairedFusionIntegration || return ex
    method = only(x for x in ex.args[end].args if Meta.isexpr(x,:function) && x.args[1]==:(worker(ex)))
    body = method.args[end].args
    @assert last(body)==:(return Main.SingleTailIntegration.worker(Main.SingleOutputIntegration.worker(Main.SingleDiagonalIntegration.worker(Main.Reuse8Integration.worker(ex)))))
    previous = last(body).args[1]
    body[end]=:(return Main.SingleBlockIntegration.worker($previous))
    ex
end

function entry(ex)
    if ex==:(include("fusion-loader.jl"))
        path=joinpath(Main.SwapBoundaryIntegration.PREVIOUS,"fusion-loader.jl")
        return :(Base.include(Main.SingleBlockIntegration.map_loader,Main,$path))
    end
    Previous.entry(ex)
end
end
