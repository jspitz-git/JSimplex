const ARM="prototype"
include("load.jl");using InteractiveUtils
f=ChainFT.Factor(Matrix{Float64}(I,4,4));types=(typeof(f.values_cache),typeof(f),Int,Int,Float64)
open(joinpath(OUT,"setter-typed.txt"),"w") do io
 code_warntype(io,ChainFT.cached_setvalue!,types;debuginfo=:source)
end
open(joinpath(OUT,"setter-llvm.txt"),"w") do io
 code_llvm(io,ChainFT.cached_setvalue!,types;debuginfo=:source)
end
open(joinpath(OUT,"getter-typed.txt"),"w") do io
 code_warntype(io,JS._upper_order,(typeof(f.upper),);debuginfo=:source)
end
println("Compiler artifacts saved; no LP solves")
