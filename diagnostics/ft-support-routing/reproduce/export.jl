const ARM="prototype"
const K=realpath(joinpath(@__DIR__,"../export-kernel"))
include(joinpath(K,"load.jl"));install!()
function numeric(f)
 (lower=f.base.lower,upper=[(copy(c.indices.ids),copy(c.values)) for c in f.upper],row_order=copy(f.upper[1].indices.order.order),column_order=copy(f.column_order),updates=[(u.pivot,copy(u.indices),copy(u.multipliers),copy(u.swapped_rows)) for u in f.updates])
end
function recover_unit(f,rho)
 n=length(rho);b=f.base;y=zeros(n);work=zeros(n)
 for row in 1:n
  original=b.row_order[row]
  y[row]=b.divide_scaling ? rho[original]*b.scaling[original] : rho[original]/b.scaling[original]
 end
 L=b.lower
 for j in 1:n
  value=y[j]
  for k in (L.colptr[j]+1):(L.colptr[j+1]-1);value+=L.nzval[k]*y[L.rowval[k]];end
  work[j]=value
 end
 c=JS._sync_triangular_rows!(f)
 for (target,origin,multiplier) in c.operations;work[origin]-=multiplier*work[target];end
 order=f.upper[1].indices.order
 physical=zeros(n)
 for row in 1:n;physical[order.order[row]]=work[c.order[row]];end
 values=zeros(n)
 for j in 1:n
  col=f.upper[j];value=0.
  for k in eachindex(col.values);value+=col.values[k]*physical[col.indices.ids[k]];end
  values[j]=value
 end
 j=argmax(abs.(values));p=f.column_order[j];unit=zeros(n);unit[p]=1.;out=zeros(n)
 JS.transpose_solve!(out,f,JS._unit_transpose_rhs(f,unit,p))
 p,unit,out,isequal(out,rho),values[j],maximum(abs,values[setdiff(1:n,j)])
end
function main()
 refs=TOML.parsefile(joinpath(SUITE,"../ft-paired-ftran/results/runtime-candidate-audit.toml"))["paired_ftran"]["samples"]
 reports=Dict{String,Any}[]
 for (i,meta) in enumerate(refs)
  source=joinpath(SUITE,"../ft-paired-ftran/results","state-"*lpad(string(i),2,'0')*".bin")
  hash=bytes2hex(open(sha256,source));data=deserialize(source);f=data.f;n=length(data.a)
  before=digest(numeric(f));@assert isnothing(f.base.fallback)&&isnothing(f.base.diagonal)
  a=copy(data.a);b=copy(data.b);xa=zeros(n);xb=zeros(n)
  JS.forward_solve!(xa,f,a);JS._ordinary_forward_solve!(xb,f,b)
  p,unit,bt,exact,peak,other=recover_unit(f,b)
  c=JS._sync_triangular_rows!(f)
  canonical=(lower=copy(f.base.lower),base_row_order=copy(f.base.row_order),scaling=copy(f.base.scaling),divide_scaling=f.base.divide_scaling,
   upper_ids=[copy(col.indices.ids) for col in f.upper],upper_values=[copy(col.values) for col in f.upper],upper_order=copy(f.upper[1].indices.order.order),upper_positions=copy(f.upper[1].indices.order.positions),column_order=copy(f.column_order),positions=copy(f.positions),
   updates=[(pivot=u.pivot,indices=copy(u.indices),multipliers=copy(u.multipliers),swapped_rows=copy(u.swapped_rows)) for u in f.updates],
   compiled_order=copy(c.order),compiled_operations=copy(c.operations),a=a,b=b,oracle_a=xa,oracle_b=xb,unit=unit,unit_row=p,oracle_unit=bt,unit_recovered_exact=exact,metadata=meta)
  @assert digest(numeric(f))==before && bytes2hex(open(sha256,source))==hash
  path=joinpath(OUT,"canonical-"*lpad(string(i),2,'0')*".bin");@assert !isfile(path);serialize(path,canonical)
  push!(reports,Dict("state"=>i,"source"=>source,"source_sha"=>hash,"canonical"=>path,"sha"=>bytes2hex(open(sha256,path)),"dimension"=>n,"iteration"=>meta["iteration"],"age"=>length(f.updates),"unit_row"=>p,"unit_recovered_exact"=>exact,"inverse_peak"=>peak,"inverse_other_max"=>other))
  println("EXPORTED ",i," recovered-unit-exact=",exact);flush(stdout)
 end
 persist(joinpath(OUT,"export.toml"),Dict("passed"=>true,"no_lp_solve"=>true,"states"=>reports))
end
Base.invokelatest(main)
