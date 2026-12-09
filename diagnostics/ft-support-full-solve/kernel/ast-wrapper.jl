function clock_body(body,token,enter,leave)
 # Construct the try node explicitly: quote interpolation adds a further
 # line-number/block wrapper, which is not the original numerical AST itself.
 wrapped=Expr(:block,:(local $token=$enter),Expr(:try,deepcopy(body),false,false,leave))
 @assert isequal(wrapped.args[2].args[1],body)
 wrapped
end
