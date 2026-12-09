# Original getter returns Union{Nothing,UpperRowOrder}; merging the immutable
# wrapper with nothing forces a box even after inlining. Consumers below use
# a concrete order only where the original next operation already requires it.
const ORDER_OPTIMIZED=get(ENV,"FT_ORDER_UNBOX","0")=="1"
const ORDER_SOURCE_CHECKS=Dict{String,Bool}()
module OrderUnbox
@inline function required_order(upper)
 if isempty(upper)
  # Same error as the original _upper_order(upper).order consumer, no scan.
  getproperty(nothing,:order)
 end
 upper[1].indices.order
end
function source(source,label)
 original=source;old="JS._upper_order(f.upper)";new="Main.OrderUnbox.required_order(f.upper)"
 n=count(old,source);@assert n>0 label
 @assert !occursin(new,source)
 out=replace(source,old=>new)
 @assert replace(out,new=>old)==original label
 Main.ORDER_SOURCE_CHECKS[label]=true;out
end
end
function install_order_consumers!()
 s=chain_definition("affected_union!")
 Core.eval(ChainFT,Meta.parse(OrderUnbox.source(s,"affected-union-original-inverse")))
 # Keep original empty/nonempty numerical branches, select before materializing
 # the map wrapper. This also preserves empty-factor BTRAN and all guard order.
 original=deepcopy(e);candidate=deepcopy(e);removed=Ref(0);split=Ref(0)
 function rewrite(x)
  x isa Expr||return x
  if x==:(order = _upper_order(factor.upper))
   removed[]+=1;return :(nothing)
  end
  if x.head===:if && x.args[1]==:(isnothing(order))
   split[]+=1;@assert length(x.args)==3
   yes=Expr(:block,:(order=nothing),deepcopy(x.args[2]))
   no=Expr(:block,:(order=factor.upper[1].indices.order),deepcopy(x.args[3]))
   @assert yes.args[2]==x.args[2] && no.args[2]==x.args[3]
   return Expr(:if,:(isempty(factor.upper)),yes,no)
  end
  Expr(x.head,map(rewrite,x.args)...)
 end
 candidate.args[2]=rewrite(candidate.args[2]);@assert removed[]==split[]==1
 @assert candidate.args[1]==original.args[1]
 ORDER_SOURCE_CHECKS["transpose-original-branches-preserved"]=true
 global INSTALLED_BTRAN_AST=deepcopy(candidate) # profile-only metadata of exact installed body
 Core.eval(JS,candidate)
 nothing
end
