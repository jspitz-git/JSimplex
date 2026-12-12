# Verify numerical equivalence with the timed overlay and the original refresh.
const DIAGNOSTICS = joinpath(pwd(), "diagnostics")
const SUITE = joinpath(DIAGNOSTICS, "ft-paired-upper-singleton-suffix-integrated")
const PREVIOUS = joinpath(DIAGNOSTICS, "ft-paired-upper-singleton-cache-integrated")
const PROBE = joinpath(DIAGNOSTICS, "ft-paired-upper-singleton-suffix-full", "probe.jl")
const SUPPORT = joinpath(DIAGNOSTICS, "ft-upper-support-integrated", "reproduce", "support-refresh.jl")

module JS end
module PackedPair end
module PairedUpperKernel end
include(joinpath(PREVIOUS, "reproduce", "cache.jl"))
include(joinpath(PREVIOUS, "reproduce", "singleton-cache.jl"))
include(SUPPORT)

function method(path, modname, name)
    mod = only(x for x in Meta.parseall(read(path, String)).args if
        Meta.isexpr(x, :module) && x.args[2] === modname)
    return only(y for x in mod.args[end].args if x isa Expr for y in (x, x.args...) if
        Meta.isexpr(y, :function) && y.args[1].args[1] === name)
end

function keep(x)
    x isa LineNumberNode && return false
    x isa Expr || return true
    (x == :(start = stamp()) || Meta.isexpr(x, :call) && x.args[1] === :record!) && return false
    return !(Meta.isexpr(x, :if) && x.args[1] == :(accepted && ACTIVE[]))
end

function numerical(x)
    x isa Expr || return x
    x == :(Main.DiagonalSuffixProbe) && return :(Main.DiagonalSuffixCache)
    return Expr(x.head, map(numerical, filter(keep, x.args))...)
end

function measured_refresh()
    installed = method(PROBE, :DiagonalSuffixProbe, :install!)
    candidate = only(x for x in installed.args[end].args if Meta.isexpr(x, :if) && x.args[1] === :candidate)
    block = candidate.args[2].args
    insert = only(x for x in block if Meta.isexpr(x, :call) && x.args[1] === :insert!)
    replace = only(x.args[2] for x in block if Meta.isexpr(x, :(=)) && x.args[1] === :refresh &&
        Meta.isexpr(x.args[2], :call) && x.args[2].args[1] == :(Main.SupportRefresh.replace_once))
    guard = insert.args[end].args[1]
    fallback = replace.args[end].args[1]
    original = replace.args[end-1].args[1]
    refresh = PairedSingletonIntegration.support_definition(SUPPORT)
    body = refresh.args[end].args
    i = only(findall(==(:(clear!(c))), body))
    insert!(body, i, guard)
    return Main.SupportRefresh.replace_once(refresh, original, fallback)
end

const IMPLEMENTATION = joinpath(SUITE, "reproduce", "suffix-cache.jl")
@assert isfile(IMPLEMENTATION) "The integrated prototype needs a certified suffix refresh"
include(IMPLEMENTATION)
for name in (:eligible_for_suffix, :publish_suffix!)
    @assert numerical(method(PROBE, :DiagonalSuffixProbe, name)) ==
            numerical(method(IMPLEMENTATION, :DiagonalSuffixCache, name)) name
end
reference = PairedSingletonIntegration.support_definition(SUPPORT)
@assert numerical(DiagonalSuffixCache.refresh_definition(reference)) == numerical(measured_refresh())
@assert numerical(reference) == numerical(PairedSingletonIntegration.support_definition(SUPPORT))
println("Integrated suffix eligibility, publication and original refresh match the measured transforms.")
