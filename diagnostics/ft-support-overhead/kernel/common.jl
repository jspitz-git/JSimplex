using JSimplex,LinearAlgebra,SparseArrays,Serialization,SHA,TOML,Logging,Statistics
const JS=JSimplex
const SUITE=realpath(joinpath(@__DIR__,".."));const OUT=joinpath(SUITE,"results")
function persist(path,d)
 open(io->TOML.print(io,d),path*".tmp","w");Base.Filesystem.rename(path*".tmp",path)
end
raw(x)=begin io=IOBuffer();serialize(io,x);take!(io) end
digest(x)=bytes2hex(sha256(raw(x)))
function definition(file,name)
 s=read(joinpath(dirname(pathof(JS)),file*".jl"),String)
 h=first(eachmatch(Regex("^function "*name*"\\(","m"),s));_,after=Meta.parse(s,h.offset);s[h.offset:prevind(s,after)]
end
function signature(e)
 s=e.args[1];while s.head!=:call;s=s.args[1];end;s
end
