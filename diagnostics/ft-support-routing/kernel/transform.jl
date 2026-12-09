# Exact text transformations, each asserted unique and invertible before eval.
const ROW_INVERSES=Dict{String,Bool}()
const ROW_ROOT=Ref{Any}(nothing)
const CACHED_NATIVE_SOURCE=Ref("")
const ROW_EDITS=Tuple{String,String}[]
function edit(source,old,new,label)
 @assert count(old,source)==1 label
 out=replace(source,old=>new;count=1)
 @assert replace(out,new=>old;count=1)==source label
 push!(ROW_EDITS,(old,new))
 ROW_INVERSES[label]=true;out
end
function edit_all(source,old,new,expected,label)
 @assert count(old,source)==expected label
 @assert !occursin(new,source) label
 out=replace(source,old=>new)
 @assert replace(out,new=>old)==source label
 # One inverse record reverses all known call sites; neither marker overlaps.
 for _ in 1:expected;push!(ROW_EDITS,(old,new));end
 ROW_INVERSES[label]=true;out
end
function inverse_body(original,result,start,label)
 restored=result
 for (old,new) in reverse(ROW_EDITS[start+1:end])
  @assert occursin(new,restored) label
  restored=replace(restored,new=>old;count=1)
 end
 @assert restored==original label
 ROW_INVERSES[label]=true;result
end
function chain_source()
 s=read(joinpath(@__DIR__,"chain.jl"),String);original=s;start=length(ROW_EDITS)
 s=edit(s," joint::JointCache{T}\n"," joint::JointCache{T}\n values_cache::Main.RowValues.Cache{T}\n","owned-field")
 s=edit(s,"0,select_joint(T,n,enabled,joint_cache))","0,select_joint(T,n,enabled,joint_cache),Main.RowValues.Cache(T,0))","owned-construction")
 s=edit(s," n=length(f.upper);old=length(f.row_columns);finite=true"," Main.RowValues.invalidate!(f,:rebuild)\n n=length(f.upper);old=length(f.row_columns);finite=true\n cache=Main.RowValues.Cache(eltype(f.work),n)","build-stage")
 s=edit(s,"   push!(f.row_columns[col.indices.ids[slot]],cid)","   push!(f.row_columns[col.indices.ids[slot]],cid)\n   push!(cache.values[col.indices.ids[slot]],col.values[slot])","build-existing-pass")
 s=edit(s," f.row_cache.upper_prefix_safe=finite\n f"," f.row_cache.upper_prefix_safe=finite\n for rid in 1:n;cache.row_ids[rid]=objectid(f.row_columns[rid]);end\n cache.upper_id=objectid(f.upper);cache.age=length(f.updates);cache.valid=true\n f.values_cache=cache\n Main.RowValues.sample!(f,:build)\n f","build-publish")
 if Main.RowValues.EXACT_BUILD
  s=edit(s," cache=Main.RowValues.Cache(eltype(f.work),n)"," # Exact values are allocated after original validation.","sized-defer")
  s=edit(s,"   push!(cache.values[col.indices.ids[slot]],col.values[slot])","   # Sized values filled by a separate linear pass after validation.","sized-no-growth")
  s=edit(s," f.row_cache.upper_prefix_safe=finite\n for rid", " f.row_cache.upper_prefix_safe=finite\n cache=Main.RowValues.exact_build(f)\n for rid", "sized-fill")
 end
 inverse_body(original,s,start,"complete-chain-inverse")
end
function chain_definition(name)
 s=read(joinpath(@__DIR__,"chain.jl"),String)
 h=first(findfirst("function "*name*"(",s));_,after=Meta.parse(s,h)
 s[h:prevind(s,after)]
end
function install_cached_kernels!()
 s=chain_definition("setvalue!");original_setter=s;start=length(ROW_EDITS)
 s=edit(s,"setvalue!(f,j,row,value)","cached_setvalue!(cache,f,j,row,value)","setter-context")
 s=edit(s," if stored!=newstored"," rid=JS._upper_order(f.upper).order[row];cid=f.column_order[j]\n values=Main.RowValues.row(cache,f,rid)\n if stored!=newstored","setter-row")
 s=edit(s,"if newstored;insert!(entries,p,cid)","if newstored\n   isnothing(values)||insert!(values,p,col.values[slot])\n   insert!(entries,p,cid)","setter-insert")
 s=edit(s,"deleteat!(entries,p);end","isnothing(values)||deleteat!(values,p);deleteat!(entries,p);end","setter-delete")
 s=edit(s," end\n nothing\nend"," elseif stored && !isnothing(values)\n  entries=f.row_columns[rid];p=searchsortedfirst(entries,cid)\n  @assert p<=length(entries)&&entries[p]==cid\n  values[p]=col.values[slot]\n end\n nothing\nend","setter-overwrite")
 s=edit(s,"\n  rid=JS._upper_order(f.upper).order[row];cid=f.column_order[j]", "\n  # row IDs already computed above", "setter-avoid-duplicate-maps")
 inverse_body(original_setter,s,start,"complete-setter-inverse")
 ORDER_OPTIMIZED&&(s=OrderUnbox.source(s,"complete-setter-inverse-order-consumer"))
 Core.eval(ChainFT,Meta.parse(s))
 s=chain_definition("eliminate!");original_eliminate=s;start=length(ROW_EDITS)
 s=edit(s,"eliminate!(f::Factor{T},first,last)","cached_eliminate!(cache,f::Factor{T},first,last)","eliminate-context")
 s=edit_all(s,"setvalue!(f,","cached_setvalue!(cache,f,",2,"eliminate-setters")
 loop_start=first(findfirst("  for cid in f.row_columns[JS._upper_order(f.upper).order[j]]",s))
 stop=last(findnext("\n  end",s,loop_start))
 original=s[loop_start:stop]
 cached="""  rid=JS._upper_order(f.upper).order[j];entries=f.row_columns[rid]
  values=Main.RowValues.row(cache,f,rid)
  if isnothing(values)
   Main.RowValues.AUDIT && (Main.RowValues.FALLBACK_ROWS[]+=1)
$original
  else
   for slot in eachindex(entries)
    cid=entries[slot];trailing=f.positions[cid];trailing<=j&&continue
    value=Main.RowValues.value(cache,f,trailing,j,values,slot);iszero(value)&&continue
    updated=f.spike[trailing]+multiplier*value
    f.spike[trailing]=iszero(updated) ? zero(T) : updated
    support!(f,cid);trailing==last&&(touched_last=true)
   end
  end"""
 s=edit(s,original,cached,"main-row-getter")
 inverse_body(original_eliminate,s,start,"complete-eliminate-inverse")
 ORDER_OPTIMIZED&&(s=OrderUnbox.source(s,"complete-eliminate-inverse-order-consumer"))
 Core.eval(ChainFT,Meta.parse(s))
 s=chain_definition("native_update_prepared!");original_native=s;start=length(ROW_EDITS)
 s=edit(s,"native_update_prepared!(f::Factor{T}","cached_native_update!(cache,f::Factor{T}","native-context")
 s=edit(s,"deleteat!(entries,slot)","deleteat!(entries,Main.RowValues.remove!(cache,f,rid,slot))","native-remove")
 s=edit(s," for rid in f.upper[n].indices.ids\n  entries=f.row_columns[rid];insert!(entries,searchsortedfirst(entries,cid),cid)\n end"," for incoming_slot in eachindex(f.upper[n].indices.ids)\n  rid=f.upper[n].indices.ids[incoming_slot]\n  entries=f.row_columns[rid];slot=searchsortedfirst(entries,cid)\n  insert!(entries,Main.RowValues.insert_value!(cache,f,rid,slot,f.upper[n].values[incoming_slot]),cid)\n end","native-insert")
 s=edit_all(s,"setvalue!(f,","cached_setvalue!(cache,f,",1,"native-setter")
 s=edit_all(s,"eliminate!(f,","cached_eliminate!(cache,f,",1,"native-eliminate")
 s=edit(s,"JS._rotate_columns!(f,p)","JS._rv_original_rotate!(f,p)","native-owned-rotation")
 inverse_body(original_native,s,start,"complete-native-inverse")
 ORDER_OPTIMIZED&&(s=OrderUnbox.source(s,"complete-native-inverse-order-consumer"))
 CACHED_NATIVE_SOURCE[]=s # exact installed source, setup-only metadata
 Core.eval(ChainFT,Meta.parse(s))
 # Preserve original methods under names before installing invalidating wrappers.
 for name in ("setvalue!","eliminate!","native_update_prepared!")
  original=chain_definition(name);cloned=replace(original,"function "*name*"("=>"function original_"*name*"(";count=1)
  @assert replace(cloned,"function original_"*name*"("=>"function "*name*"(";count=1)==original
  Core.eval(ChainFT,Meta.parse(cloned))
 end
 @eval ChainFT begin
  function setvalue!(f,j,row,value)
   Main.RowValues.invalidate!(f,:private_setter);original_setvalue!(f,j,row,value)
  end
  function eliminate!(f::Factor{T},first,last) where T
   Main.RowValues.invalidate!(f,:private_eliminate);original_eliminate!(f,first,last)
  end
  function native_update_prepared!(f::Factor{T},d::AbstractVector,p::Integer,k::Int) where T
   Main.RowValues.invalidate!(f,:private_native);original_native_update_prepared!(f,d,p,k)
  end
 end
 # An externally called factor-level rotation is untracked: invalidate first.
 rotate=Meta.parse(Main.definition("triangular_factorization","_rotate_columns!"))
 Main.signature(rotate).args[1]=:_rv_original_rotate!
 Core.eval(JS,rotate)
 @eval JS function _rotate_columns!(f::Main.ChainFT.Factor,p::Int,last::Int=length(f.column_order))
  Main.RowValues.invalidate!(f,:private_rotate);_rv_original_rotate!(f,p,last)
 end
 joint=read(joinpath(@__DIR__,"joint.jl"),String)
 start=first(findfirst("function joint_update!",joint));_,stop=Meta.parse(joint,start)
 source=joint[start:prevind(joint,stop)]
 saved=replace(source,"function joint_update!("=>"function original_joint_update!(";count=1)
 Core.eval(ChainFT,Meta.parse(saved))
 @eval ChainFT function joint_update!(f::Factor{T},p) where T
  Main.RowValues.invalidate!(f,:private_joint);original_joint_update!(f,p)
 end
 # Root keeps original preparation/eligibility/tally and exception semantics.
 root=read(joinpath(@__DIR__,"joint.jl"),String)
 h=first(findfirst("function JS.replace_column!",root));_,after=Meta.parse(root,h);root=root[h:prevind(root,after)];original_root=root;start=length(ROW_EDITS)
 root=edit(root," k=JS._prepare_spike!"," cache=Main.RowValues.acquire(f)\n try\n k=JS._prepare_spike!","root-context")
 root=edit(root,"  joint_update!(f,k)","  Main.RowValues.invalidate!(f,:joint);joint_update!(f,k)","root-joint")
 root=edit(root,"native_update_prepared!(f,d,p,k)","isnothing(cache) ? native_update_prepared!(f,d,p,k) : cached_native_update!(cache,f,d,p,k)","root-kernel")
 root=edit(root," if reason===:accepted"," result=if reason===:accepted","root-result")
 tail="\n if !isnothing(cache)&&cache.valid;cache.age=length(f.updates);end\n if Main.RowValues.AUDIT && length(f.updates) in (1,120,239);Main.RowValues.sample!(f,:update);end\n result\n catch\n  Main.RowValues.invalidate!(f,:exception);rethrow()\n end\nend"
 root=edit(root,"\nend",tail,"root-exception-commit")
 inverse_body(original_root,root,start,"complete-root-inverse")
 ROW_ROOT[]=Meta.parse(root)
 Core.eval(ChainFT,ROW_ROOT[])
end
