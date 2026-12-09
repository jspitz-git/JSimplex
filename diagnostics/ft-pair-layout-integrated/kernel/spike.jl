module SpikeDirect
const JS=Main.JS
const ENABLED=get(ENV,"FT_SPIKE","1")=="1"
const AUDIT=get(ENV,"FT_SPIKE_AUDIT","0")=="1"
const ACTIVE=Ref(false)
const ORACLE=Ref(false)
const COUNTS=Dict{String,Int}()
const BEFORE=WeakKeyDict{Any,Any}() # audit-only vector, never retains its key
@inline note(k,n=1)=AUDIT&&ACTIVE[]&&!ORACLE[] ? (COUNTS[k]=get(COUNTS,k,0)+n;nothing) : nothing
function reset!();empty!(COUNTS);ACTIVE[]=true;nothing;end
function report()
 Dict("enabled"=>ENABLED,"audit"=>AUDIT,"counts"=>copy(COUNTS),"new_retained_numeric_plain_bytes"=>0,
  "audit_scratch_bytes"=>sum(sizeof(v) for v in values(BEFORE);init=0))
end
@inline supported(f,d,cache)=!isnothing(cache)&&(!f.joint.enabled || Main.BtranReuse.compatible(f))&&
 eltype(f.work) in (Float32,Float64)&&d isa Vector{eltype(f.work)}
function check_borrow!(f,d,position,source,pivot_row,zero_tolerance)
 AUDIT&&ACTIVE[]||return source
 before=get!(()->similar(f.spike),BEFORE,f);resize!(before,length(f.spike));copyto!(before,f.spike)
 old=ORACLE[];ORACLE[]=true
 try
  # Original guards/search/copy, without any matrix/factor copy or new solve.
  p=JS._prepare_spike!(f,d,pivot_row,zero_tolerance)
  @assert p==position
  @assert length(source)==length(f.spike)
  @assert all(Main.RowValues.samebits(source[i],f.spike[i]) for i in eachindex(source))
 finally
  copyto!(f.spike,before);ORACLE[]=old
 end
 note("oracle_borrow_equal");source
end
function prepare_for_test(f,d,p,tol,cache)
 if supported(f,d,cache)
  k=JS._sd_validate_spike!(f,d,p,tol)
  return k,JS._sd_source_spike!(f,d,k,p,tol)
 end
 JS._prepare_spike!(f,d,p,tol),f.spike
end
end
const SPIKE_SOURCE_CHECKS=Dict{String,Bool}()
const SPIKE_ROOT=Ref{Any}(nothing)
const SPIKE_NATIVE=Ref{Any}(nothing)
function install_spike!()
 # Preserve complete cached root under a local name for independent unit arm.
 original=deepcopy(ROW_ROOT[]);saved=deepcopy(original);signature(saved).args[1]=:saved_replace_column!
 @assert saved.args[2]==original.args[2];Core.eval(ChainFT,saved)
 SPIKE_SOURCE_CHECKS["saved_root_body"]=true
 # Audit observer uses an exact numerical body clone and records post-return.
 if SpikeDirect.AUDIT
  text=read(joinpath(dirname(pathof(JS)),"triangular_spikes.jl"),String)
  h=first(findfirst("function _copy_prepared_spike!(",text));_,after=Meta.parse(text,h)
  source=text[h:prevind(text,after)]
  # definition() selects the native method; verify against the actual signature.
  ex=Meta.parse(source);@assert occursin("direction::Vector{T}",string(ex.args[1]))
  signature(ex).args[1]=:_sd_saved_copy_spike!
  Core.eval(JS,ex)
  @eval JS function _copy_prepared_spike!(f::Main.ChainFT.Factor{T},d::Vector{T}) where {T<:Union{Float32,Float64}}
   hit=_sd_saved_copy_spike!(f,d)
   Main.SpikeDirect.note(hit ? "original_copy_hits" : "original_reconstructions")
   hit&&Main.SpikeDirect.note("original_copied_elements",length(d))
   hit
  end
  SPIKE_SOURCE_CHECKS["copy_observer_original_body"]=true
 end
 SpikeDirect.ENABLED||return nothing
 src=rstrip(definition("triangular_factorization","_prepare_spike!"))
 marker="    _copy_prepared_spike!(factor, tableau_column) && return position\n"
 @assert count(marker,src)==1
 prefix,suffix=split(src,marker;limit=2)
 @assert prefix*marker*suffix==src
 validation=Meta.parse(prefix*"    return position\nend")
 signature(validation).args[1]=:_sd_validate_spike!
 Core.eval(JS,validation)
 SPIKE_SOURCE_CHECKS["all_original_guard_prefix"]=true
 @assert endswith(suffix,"    return position\nend")
 numerical_suffix=replace(suffix,r"    return position\nend$"=>"    return factor.spike\nend")
 body="""
function _sd_source_spike!(factor::Main.ChainFT.Factor{T},tableau_column::Vector{T},position::Int,pivot_row::Integer,zero_tolerance::Real) where {T<:Union{Float32,Float64}}
    n = _backend_dimension(factor.base)
    prepared = factor.row_cache.prepared
    if !isnothing(prepared)
        for entry in prepared.entries
            if entry.destination === tableau_column && isequal(entry.direction, tableau_column)
                source = entry.spike
                # Ordinary cache buffers are owned and separate. Malformed
                # dimensions or a packed-destination alias keep the old copy.
                if length(source)!=n || Base.mightalias(source,factor.spike) ||
                        Base.mightalias(source,factor.upper[position].values)
                    copyto!(factor.spike,source)
                    Main.SpikeDirect.note("alias_or_dimension_copies")
                    return factor.spike
                end
                Main.SpikeDirect.note("borrow_hits")
                Main.SpikeDirect.note("borrowed_elements",length(source))
                return Main.SpikeDirect.check_borrow!(factor,tableau_column,position,source,pivot_row,zero_tolerance)
            end
        end
    end
    Main.SpikeDirect.note("reconstructions")
"""*numerical_suffix
 @assert occursin("entry.destination === tableau_column && isequal(entry.direction, tableau_column)",body)
 @assert replace(numerical_suffix,r"    return factor.spike\nend$"=>"    return position\nend")==suffix
 Core.eval(JS,Meta.parse(body));SPIKE_SOURCE_CHECKS["lookup_and_reconstruction_original"]=true
 # Only the source supplied to the original packer changes; its two passes,
 # finite-entry tracking, buffers and all subsequent rotations stay identical.
 rotate=Meta.parse(definition("triangular_factorization","_rotate_columns!"));old=deepcopy(rotate)
 signature(rotate).args[1]=:_sd_rotate_columns!
 insert!(signature(rotate).args,4,:prepared_source)
 function rewrite(x,a,b,hits=Ref(0))
  if x==a;hits[]+=1;return deepcopy(b);end
  x isa Expr ? Expr(x.head,map(y->rewrite(y,a,b,hits),x.args)...) : x
 end
 a=:(replacement = _packed_column!(factor.upper[position], factor.spike, factor.row_cache))
 b=:(replacement = _packed_column!(factor.upper[position], prepared_source, factor.row_cache))
 hits=Ref(0);rotate=rewrite(rotate,a,b,hits);@assert hits[]==1
 back=rewrite(deepcopy(rotate),b,a)
 deleteat!(signature(back).args,4);signature(back).args[1]=:_rotate_columns!
 @assert isequal(back,old);Core.eval(JS,rotate);SPIKE_SOURCE_CHECKS["rotation_inverse"]=true
 native=Meta.parse(CACHED_NATIVE_SOURCE[]);old=deepcopy(native)
 signature(native).args[1]=:direct_cached_native_update!;push!(signature(native).args,:(prepared_source::Vector{T}))
 hits=Ref(0);native=rewrite(native,:(JS._rv_original_rotate!(f,p)),:(JS._sd_rotate_columns!(f,p,prepared_source)),hits);@assert hits[]==1
 back=rewrite(deepcopy(native),:(JS._sd_rotate_columns!(f,p,prepared_source)),:(JS._rv_original_rotate!(f,p)))
 pop!(signature(back).args);signature(back).args[1]=:cached_native_update!
 @assert isequal(back,old);SPIKE_NATIVE[]=deepcopy(native);Core.eval(ChainFT,native);SPIKE_SOURCE_CHECKS["native_inverse"]=true
 root=deepcopy(ROW_ROOT[]);old=deepcopy(root)
 a=:(k = JS._prepare_spike!(f,d,p,zero_tolerance))
 b=quote
  if Main.SpikeDirect.supported(f,d,cache)
   k=JS._sd_validate_spike!(f,d,p,zero_tolerance)
   prepared_source=JS._sd_source_spike!(f,d,k,p,zero_tolerance)
  else
   k=JS._prepare_spike!(f,d,p,zero_tolerance)
   prepared_source=f.spike
  end
 end
 hits=Ref(0);root=rewrite(root,a,b,hits);@assert hits[]==1
 call=:(cached_native_update!(cache,f,d,p,k));newcall=:(direct_cached_native_update!(cache,f,d,p,k,prepared_source))
 hits=Ref(0);root=rewrite(root,call,newcall,hits);@assert hits[]==1
 back=rewrite(rewrite(deepcopy(root),newcall,call),b,a)
 @assert isequal(back,old);SPIKE_ROOT[]=deepcopy(root);Core.eval(ChainFT,root);SPIKE_SOURCE_CHECKS["root_inverse"]=true
 nothing
end
