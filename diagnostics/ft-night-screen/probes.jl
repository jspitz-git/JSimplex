module NightProbes

const ARM = ENV["FT_NIGHT_ARM"]
const FORWARD = ARM in ("forward", "forward-single", "forward-pair")
const SINGLE = ARM in ("forward", "forward-single")
const PAIRED = ARM in ("forward", "forward-pair")
const CHECKS = Set{Symbol}()

# The existing BTRAN groups are keyed by the forward target. A self-write
# already forms its own group, so other sources remain untouched within it.
@inline function replay_forward!(work, cache)
    groups = Main.GroupedHistory.prepare!(cache)
    ops = cache.operations
    for g in eachindex(groups)
        first_slot, target = groups[g]
        last_slot = g < length(groups) ? groups[g+1][1]-1 : length(ops)
        value = work[target]
        for k in first_slot:last_slot
            _, source, coefficient = ops[k]
            value += coefficient * work[source]
        end
        work[target] = value
    end
    work
end

@inline function replay_pair!(data, cache, pack, firstlane, secondlane)
    groups = Main.GroupedHistory.prepare!(cache)
    ops = cache.operations
    for g in eachindex(groups)
        first_slot, target = groups[g]
        last_slot = g < length(groups) ? groups[g+1][1]-1 : length(ops)
        value = data[target]
        a, b = firstlane(value), secondlane(value)
        for k in first_slot:last_slot
            _, source, coefficient = ops[k]
            other = data[source]
            a += coefficient * firstlane(other)
            b += coefficient * secondlane(other)
        end
        data[target] = pack(a,b)
    end
    data
end

function name(ex)
    ex isa Expr && ex.head === :function || return nothing
    sig = ex.args[1]
    while sig isa Expr && sig.head in (:where, :(::))
        sig = sig.args[1]
    end
    sig isa Expr && sig.head === :call ? sig.args[1] : nothing
end

function replace_loop!(ex, binding, new, tag)
    body = ex.args[2].args
    slot = only(findall(x -> x isa Expr && x.head === :for && x.args[1] == binding, body))
    body[slot] = new
    push!(CHECKS,tag)
    ex
end

function eval_forward(mod, ex)
    if name(ex) === :_finish_triangular_forward! && SINGLE
        @assert occursin("TrialLowerBackend", string(ex.args[1]))
        replace_loop!(ex, :((target, source, multiplier) = cache.operations), quote
            if operation === Val(:add) && destination isa Vector{Float64}
                Main.NightProbes.replay_forward!(destination, cache)
            else
                for (target, source, multiplier) in cache.operations
                    _compiled_row_operation!(destination, target, source, multiplier, operation)
                end
            end
        end, :forward_single)
    end
    Core.eval(mod,ex)
end

function map_file(ex, file)
    ex isa Expr || return ex
    if ex.head === :call && ex.args[1] === :include && length(ex.args) == 2
        target = ex.args[2]
        if target in ("select-proof.jl", "install-layout.jl", "paired.jl")
            return :(Main.NightProbes.load($(joinpath(dirname(file),target))))
        elseif target === :LOWER_PROOF_FILE
            return :(Main.NightProbes.load(LOWER_PROOF_FILE))
        end
    elseif basename(file) == "adaptive.jl" && ex == :(Core.eval(JS,Meta.parse(s)))
        return :(Main.NightProbes.eval_forward(JS,Meta.parse(s)))
    elseif basename(file) == "paired.jl" && name(ex) === :kernel! && PAIRED
        return replace_loop!(ex, :((target, origin, multiplier) = cache.operations),
            :(Main.NightProbes.replay_pair!(lower_data, cache, pack, firstlane, secondlane)), :forward_pair)
    end
    Expr(ex.head,map(a->map_file(a,file),ex.args)...)
end

load(file) = Base.include(ex->map_file(ex,file), Main, file)

function source(js, symbol)
    file=joinpath(dirname(pathof(js)),"dual_simplex.jl")
    first(ex for ex in Meta.parseall(read(file,String)).args if name(ex) === symbol)
end

function edit(text, old, new)
    @assert count(old,text) == 1 old
    replace(text,old=>new;count=1)
end

function install_floor!(js, audit)
    ex=source(js,:_dual_row_residual_ratio)
    original=deepcopy(ex)
    original.args[1].args[1].args[1]=:_night_original_row_residual
    Core.eval(js,original)
    body=string(ex.args[2])
    body=edit(body,"worst_ratio = zero(T)","""floor = workspace.options.zero_tolerance
        if !(isfinite(floor) && floor > 0.0)
            return _night_original_row_residual(workspace,rho,leaving_row)
        end
        worst_floor = zero(T)
        worst_ratio = zero(T)""")
    body=edit(body,"worst_ratio = max(worst_ratio, abs(residual) / tolerance)","""if tolerance == floor
            worst_floor = max(worst_floor, abs(residual))
        else
            worst_ratio = max(worst_ratio, abs(residual) / tolerance)
        end""")
    body=edit(body,"return worst_ratio","return max(worst_ratio, worst_floor / floor)")
    sym=audit ? :_si_saved__dual_row_residual_ratio : :_dual_row_residual_ratio
    sig=:($sym(workspace::SimplexWorkspace{Float64},rho::Vector{Float64},leaving_row::Int))
    Core.eval(js,Expr(:function,sig,Expr(:block,:(local T = Float64),Meta.parse(body))))
    push!(CHECKS,:row_floor)
end

function install_tail!(js, audit)
    ex=source(js,:_dual_direction_residual_ok!)
    body=string(ex.args[2])
    body=edit(body,"pivot_tolerance = sqrt(eps(one(T))) * abs(pivot)",
              "pivot_tolerance = sqrt(eps(one(T))) * abs(pivot)\nvalid = true")
    head, tail = split(body, "valid = true"; limit=2)
    tail=edit(tail,"@inbounds for row = eachindex(residual)",
              "@inbounds @simd for row = eachindex(residual)")
    body=head * "valid = true" * tail
    body=edit(body,"isfinite(residual[row]) && isfinite(scale[row]) || return false","finite = isfinite(residual[row]) & isfinite(scale[row])")
    body=edit(body,"abs(residual[row]) <= tolerance || return false","valid &= finite & (abs(residual[row]) <= tolerance)")
    body=edit(body,"return true","return valid")
    sym=audit ? :_si_saved__dual_direction_residual_ok! : :_dual_direction_residual_ok!
    sig=:($sym(workspace::SimplexWorkspace{Float64},direction::Vector{Float64},pivot::Float64))
    Core.eval(js,Expr(:function,sig,Expr(:block,:(local T = Float64),Meta.parse(body))))
    push!(CHECKS,:direction_tail)
end

function install_finite!(js)
    @eval js function _finite_values(values::Vector{Float64}, ::Val{P}) where P
        if P && get_zero_subnormals()
            valid=true
            @inbounds @simd for value in values
                valid &= isfinite(value) & (value > 0.0)
            end
            return valid
        end
        bad=UInt64(0)
        @inbounds @simd for i in eachindex(values)
            bits=reinterpret(UInt64,values[i])
            invalid=bits & 0x7ff0000000000000 == 0x7ff0000000000000
            if P
                invalid |= (bits - UInt64(1)) >= 0x7fefffffffffffff
            end
            bad |= UInt64(invalid)
        end
        iszero(bad)
    end
    push!(CHECKS,:finite_bits)
end

function install!(js,audit)
    ARM in ("row-floor","residuals") && install_floor!(js,audit)
    ARM in ("direction-tail","residuals") && install_tail!(js,audit)
    ARM == "finite-bits" && install_finite!(js)
    nothing
end
end
