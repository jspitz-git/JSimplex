module AdaptiveStages
const WORK=get(ENV,"FT_ADAPT_WORK","0")=="1"
const COUNTS=Dict{String,Int}()
@inline note(k,n=1)=WORK ? (COUNTS[k]=get(COUNTS,k,0)+n;nothing) : nothing
function lower_single!(x,L,enabled)
 for j in eachindex(x)
  v=x[j]
  if enabled && iszero(v);note("lower_skipped_columns");continue;end
  @inbounds for k in (L.colptr[j]+1):(L.colptr[j+1]-1)
   x[L.rowval[k]]-=L.nzval[k]*v;note("lower_terms")
  end
 end
 x
end
function lower_pair!(x,y,L,sx,sy)
 for j in eachindex(x)
  a=x[j];b=y[j]
  ax=!sx||!iszero(a);ay=!sy||!iszero(b)
  note("lower_skipped_columns",Int(!ax)+Int(!ay))
  if ax&&ay
   @inbounds for k in (L.colptr[j]+1):(L.colptr[j+1]-1)
    i=L.rowval[k];c=L.nzval[k];x[i]-=c*a;y[i]-=c*b;note("lower_terms",2)
   end
  elseif ax
   @inbounds for k in (L.colptr[j]+1):(L.colptr[j+1]-1)
    x[L.rowval[k]]-=L.nzval[k]*a;note("lower_terms")
   end
  elseif ay
   @inbounds for k in (L.colptr[j]+1):(L.colptr[j+1]-1)
    y[L.rowval[k]]-=L.nzval[k]*b;note("lower_terms")
   end
  end
 end
 x
end
@inline function scatter!(x,col,diag,v)
 ids=col.indices.ids
 if !isempty(ids)&&ids[end]==diag
  @inbounds for k in 1:length(ids)-1;x[ids[k]]-=col.values[k]*v;note("upper_terms");end
 else
  @inbounds for k in eachindex(ids)
   i=ids[k];i==diag&&continue;x[i]-=col.values[k]*v;note("upper_terms")
  end
 end
end
@inline function scatter_pair!(x,y,col,diag,a,b)
 ids=col.indices.ids
 if !isempty(ids)&&ids[end]==diag
  @inbounds for k in 1:length(ids)-1
   i=ids[k];c=col.values[k];x[i]-=c*a;y[i]-=c*b;note("upper_terms",2)
  end
 else
  @inbounds for k in eachindex(ids)
   i=ids[k];i==diag&&continue;c=col.values[k];x[i]-=c*a;y[i]-=c*b;note("upper_terms",2)
  end
 end
end
function upper_single!(x,upper,columns,order,enabled)
 for j in Iterators.reverse(columns)
  col=upper[j];diag=order.order[j]
  d=Main.JS._upper_diagonal(col,j);v=x[diag]/d;x[diag]=v
  if enabled && iszero(v);note("upper_skipped_columns");continue;end
  scatter!(x,col,diag,v)
 end
 x
end
function upper_pair!(x,y,upper,columns,order,sx,sy)
 for j in Iterators.reverse(columns)
  col=upper[j];diag=order.order[j]
  d=Main.JS._upper_diagonal(col,j);a=x[diag]/d;b=y[diag]/d;x[diag]=a;y[diag]=b
  ax=!sx||!iszero(a);ay=!sy||!iszero(b)
  note("upper_skipped_columns",Int(!ax)+Int(!ay))
  if ax&&ay;scatter_pair!(x,y,col,diag,a,b)
  elseif ax;scatter!(x,col,diag,a)
  elseif ay;scatter!(y,col,diag,b);end
 end
 x
end
end
