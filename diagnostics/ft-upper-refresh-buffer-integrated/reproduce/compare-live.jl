# Verify that the plain entry points use the measured numerical transforms.
include("upper-buffer.jl")

without_lines(x) = x
without_lines(x::Expr) = Expr(x.head, map(without_lines, filter(e -> !(e isa LineNumberNode), x.args))...)
method(body, call) = only(x for x in body if Meta.isexpr(x, :function) && x.args[1] == call)
parse_file(path) = Meta.parseall(read(path, String))
body(ex, name) = only(x for x in ex.args if Meta.isexpr(x, :module) && x.args[2] === name).args[end].args

root = pwd()
measured = joinpath(root, "diagnostics/ft-upper-refresh-buffer-screen")
compiled = body(parse_file(joinpath(@__DIR__, "upper-buffer.jl")), :UpperRefreshBuffer)
for call in (:(try_adopt!(fresh, old)), :(try_bulk!(f, signs)))
    @assert without_lines(method(compiled, call)) == without_lines(method(parse_file(joinpath(measured, "reuse.jl")).args, call))
end

kernel = joinpath(root, "diagnostics/ft-ftran-history-integrated/kernel/reuse-slim.jl")
refactor = UpperRefreshBuffer.refactor_definition(kernel)
commit = only(findall(x -> Meta.isexpr(x, :for) && x.args[1] == :(name = fieldnames(typeof(f))), refactor.args[2].args))
@assert refactor.args[2].args[commit-1] == :(Main.UpperRefreshBuffer.adopt_index!(candidate, f))
deleteat!(refactor.args[2].args, commit-1)
@assert without_lines(refactor) == without_lines(method(body(parse_file(kernel), :ReuseSlim), :(refactor!(f,B))))

screen = body(parse_file(joinpath(measured, "worker.jl")), :FirstUpperScreen)
measured_install = method(screen, :(install!())).args[2].args
insertion = only(x for x in measured_install if Meta.isexpr(x, :call) && x.args[1] === :insert!)
@assert insertion.args[2:3] == [:statements, :commit]
measured_guard = insertion.args[4].args[1]
plain_guard = only(x for x in method(compiled, :(adopt_index!(candidate, f))).args[2].args if Meta.isexpr(x, :if))
@assert measured_guard.args[1] == :(eltype(f.work) === Float64 && Main.FirstUpperScreen.try_adopt!(candidate, f))
@assert plain_guard.args[1] == :(eltype(f.work) === Float64 && try_adopt!(candidate, f))

predecessor = joinpath(root, "diagnostics/ft-upper-fresh-refresh-integrated/reproduce")
original = only(x for x in parse_file(joinpath(predecessor, "fresh-refresh.jl")).args if Meta.isexpr(x, :module))
transformed = UpperRefreshBuffer.fresh_entry(deepcopy(original))
changed = transformed.args[end].args
unsigned = method(changed, :(unsigned!(f, c)))
statements = unsigned.args[2].args
first = only(findall(==(:(columns = Main.UpperRefreshBuffer.first_index!(f, c.signs))), statements))
statements[first] = :(columns = Main.JS._sign_cached_index!(f, c.signs))
worker = method(changed, :(worker(ex)))
@assert last(worker.args[2].args) == :(return Main.UpperRefreshBuffer.worker(ex))
worker.args[2].args[end] = :(return ex)
@assert without_lines(transformed) == without_lines(original)

plain = filter(x -> !(x isa LineNumberNode), method(compiled, :(first_index!(f, signs))).args[2].args)
@assert last(plain) == :(return Main.JS._sign_cached_index!(f, signs))
@assert plain[1].args[1] == :(try_bulk!(f, signs))
@assert last(plain[1].args[2].args) == :(return f.row_cache.active_upper)
measured_first = method(screen, :(first_index!(f, signs))).args[2].args
@assert :(active = f.row_cache.active_upper) in measured_first
@assert :(result = reference!(f, signs)) in measured_first
@assert only(x for x in measured_first if Meta.isexpr(x, :if) && occursin("try_bulk!", string(x))).args[1] ==
    :(MODE in ("replay", "bulk") && try_bulk!(f, signs))
@assert without_lines(:(reference!(f, signs) = Main.JS._sign_cached_index!(f, signs))) in map(without_lines, screen)

println("Measured buffer transfer and bulk refresh match the integrated solve transforms.")
