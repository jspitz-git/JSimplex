include("load-current.jl")
using Test
function forward_support(f,rhs)
 n=length(rhs);L=f.base.lower;c=JS._sync_triangular_rows!(f);order=f.upper[1].indices.order
 mark=BitVector(!iszero(rhs[f.base.row_order[i]]) for i in 1:n)
 initial=count(mark);lv=0;ln=nnz(L)-n
 for j in 1:n
  mark[j] || continue
  for k in (L.colptr[j]+1):(L.colptr[j+1]-1);mark[L.rowval[k]]=true;lv+=1;end
 end
 afterL=count(mark);lmask=copy(mark);hv=0;hm=falses(length(c.operations))
 for (i,(target,origin,mu)) in enumerate(c.operations)
  if mark[origin];mark[target]=true;hv+=1;hm[i]=true;end
 end
 afterH=count(mark);umark=falses(n)
 for row in 1:n;umark[order.order[row]]=mark[c.order[row]];end
 uv=0;un=0;columns=JS._dense_upper_columns(f)
 for j in Iterators.reverse(columns)
  col=f.upper[j];un+=length(col.values)-1
  umark[order.order[j]] || continue
  for k in 1:(length(col.values)-1);umark[col.indices.ids[k]]=true;uv+=1;end
 end
 afterU=count(umark)
 Dict("input_nonzero"=>initial,"after_lower"=>afterL,"after_history"=>afterH,"after_upper"=>afterU,"lower_total_terms"=>ln,"lower_reached_terms"=>lv,"history_total_operations"=>length(c.operations),"history_reached_operations"=>hv,"upper_total_terms"=>un,"upper_reached_terms"=>uv),lmask,hm,umark
end
function lower_rows(L)
 n=size(L,1);ptr=zeros(Int,n+1)
 for j in 1:n,k in (L.colptr[j]+1):(L.colptr[j+1]-1);ptr[L.rowval[k]+1]+=1;end
 ptr[1]=1;for i in 1:n;ptr[i+1]+=ptr[i];end
 cols=Vector{Int}(undef,ptr[end]-1);cursor=copy(ptr)
 for j in 1:n,k in (L.colptr[j]+1):(L.colptr[j+1]-1);i=L.rowval[k];cols[cursor[i]]=j;cursor[i]+=1;end
 ptr,cols
end
function transpose_support(f,p,ptr,cols)
 n=length(f.work);c=JS._sync_triangular_rows!(f);order=f.upper[1].indices.order
 mark=falses(n);queue=Int[];start=f.positions[p];mark[order.order[start]]=true;push!(queue,order.order[start]);edges=0
 cursor=1
 while cursor<=length(queue)
  rid=queue[cursor];cursor+=1
  for cid in f.row_columns[rid]
   j=f.positions[cid];dest=order.order[j];edges+=1
   if !mark[dest];mark[dest]=true;push!(queue,dest);end
  end
 end
 uv=0;un=0
 for j in JS._dense_upper_columns(f)
  # Existing unit-prefix optimization already avoids these coefficient loops.
  j>=start && (un+=length(f.upper[j].values)-1)
  mark[order.order[j]] && (uv+=length(f.upper[j].values)-1)
 end
 afterU=count(mark);hmark=falses(n)
 for row in 1:n;hmark[c.order[row]]=mark[order.order[row]];end
 hv=0
 for (target,origin,mu) in Iterators.reverse(c.operations)
  if hmark[target];hmark[origin]=true;hv+=1;end
 end
 afterH=count(hmark);empty!(queue);append!(queue,findall(hmark));cursor=1;ledges=0
 while cursor<=length(queue)
  i=queue[cursor];cursor+=1
  for k in ptr[i]:(ptr[i+1]-1)
   j=cols[k];ledges+=1
   if !hmark[j];hmark[j]=true;push!(queue,j);end
  end
 end
 lv=0;L=f.base.lower
 for j in 1:n;hmark[j] && (lv+=L.colptr[j+1]-L.colptr[j]-1);end
 Dict("input_nonzero"=>1,"unit_logical_position"=>start,"after_upper"=>afterU,"after_history"=>afterH,"after_lower"=>count(hmark),"upper_total_terms_after_existing_prefix"=>un,"upper_reached_terms"=>uv,"history_total_operations"=>length(c.operations),"history_reached_operations"=>hv,"lower_total_terms"=>nnz(L)-n,"lower_reached_terms"=>lv,"upper_graph_visits"=>edges,"lower_graph_visits"=>ledges)
end
function timed_native(f,d,kind,reps)
 n=length(d.a);out=zeros(n);s=PairFT.State(n)
 call=kind=="entering" ? ()->JS.forward_solve!(out,f,d.a) : kind=="dse" ? ()->JS._ordinary_forward_solve!(out,f,d.b) : kind=="unit_btran" ? ()->JS.transpose_solve!(out,f,JS._unit_transpose_rhs(f,d.unit,d.unit_row)) : ()->PairFT.kernel!(out,s,f,d.a,d.b)
 call();GC.gc();t=@timed for i in 1:reps;call();end
 expected=kind=="entering"||kind=="paired" ? d.oracle_a : kind=="dse" ? d.oracle_b : d.oracle_unit
 @assert isequal(out,expected)
 kind=="paired" && @assert isequal(s.tau,d.oracle_b)
 Dict("scope"=>kind,"calls"=>reps,"seconds"=>t.time,"gc"=>t.gctime,"compile"=>t.compile_time,"bytes"=>t.bytes,"allocations"=>Base.gc_alloc_count(t.gcstats))
end
function main()
 @assert Threads.nthreads()==BLAS.get_num_threads()==1 && BtranReuse.ENABLED && ReuseSlim.ENABLED
 export_data=TOML.parsefile(joinpath(OUT,"export.toml"));records=Dict{String,Any}[]
 for entry in export_data["states"]
  d=deserialize(entry["canonical"]);@assert bytes2hex(open(sha256,entry["canonical"]))==entry["sha"]
  f=restore(d);n=length(d.a);out=zeros(n)
  JS.forward_solve!(out,f,d.a);@assert isequal(out,d.oracle_a)
  JS._ordinary_forward_solve!(out,f,d.b);@assert isequal(out,d.oracle_b)
  JS.transpose_solve!(out,f,JS._unit_transpose_rhs(f,d.unit,d.unit_row));@assert isequal(out,d.oracle_unit)
  a,la,ha,ua=forward_support(f,d.a);b,lb,hb,ub=forward_support(f,d.b)
  index=@timed lower_rows(f.base.lower);ptr,cols=index.value
  bt=transpose_support(f,d.unit_row,ptr,cols)
  pair=Dict("lower_shared_reached_terms"=>sum((f.base.lower.colptr[j+1]-f.base.lower.colptr[j]-1) for j in 1:n if la[j]||lb[j]),"history_shared_reached_operations"=>count(ha.|hb),"upper_shared_reached_terms"=>sum(length(f.upper[j].values)-1 for j in JS._dense_upper_columns(f) if ua[f.upper[1].indices.order.order[j]]||ub[f.upper[1].indices.order.order[j]]))
  timings=[timed_native(f,d,kind,20) for kind in ("entering","dse","unit_btran","paired")]
  push!(records,Dict("state"=>entry["state"],"iteration"=>entry["iteration"],"age"=>entry["age"],"dimension"=>n,"unit_recovered_exact"=>d.unit_recovered_exact,"entry"=>a,"dse"=>b,"unit_btran"=>bt,"paired"=>pair,"lower_row_index_seconds"=>index.time,"lower_row_index_bytes"=>index.bytes,"lower_row_index_payload_bytes"=>sizeof(ptr)+sizeof(cols),"timings"=>timings,"oracle_exact"=>true,"current_native_no_fallback"=>expected_factor(f)))
  println("SCREEN ",entry["state"]," aL=",a["after_lower"]," aU=",a["after_upper"]," unitL=",bt["after_lower"]);flush(stdout)
 end
 persist(joinpath(OUT,"screen.toml"),Dict("passed"=>true,"states"=>records,"no_lp_solve"=>true,"scope"=>"14 real paired-DSE states, not weighted full-solve coverage"))
end
Base.invokelatest(main)
