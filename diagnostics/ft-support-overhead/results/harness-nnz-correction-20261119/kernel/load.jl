include("unbox.jl")
if get(ENV,"FT_ROW_CANDIDATE","0")=="1"
 include("row-values.jl");include("sized-build.jl");include("transform.jl")
 installer=read(joinpath(@__DIR__,"install.jl"),String)
 candidate=chain_source()
 installer=edit(installer,"include(\"chain.jl\")","Base.include_string(Main,Main.ROW_CHAIN_SOURCE,joinpath(@__DIR__,\"chain.jl\"))","chain-load")
 const ROW_CHAIN_SOURCE=candidate
 Base.include_string(Main,installer,joinpath(@__DIR__,"install.jl"))
 Base.invokelatest(install_cached_kernels!)
else
 include("install.jl")
end

ORDER_OPTIMIZED&&install_order_consumers!()
