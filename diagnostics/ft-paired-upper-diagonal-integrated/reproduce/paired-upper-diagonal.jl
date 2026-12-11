module PairedUpperDiagonal

const PREVIOUS = joinpath(@__DIR__, "../../ft-upper-refresh-buffer-integrated/reproduce")
const INSTALLED = Ref(false)

function kernel_definition(path)
    parsed = Meta.parseall(read(path, String))
    packed = only(ex for ex in parsed.args if Meta.isexpr(ex, :module) && ex.args[2] === :PackedPair)
    kernel = only(ex for ex in packed.args[end].args if Meta.isexpr(ex, :function) &&
        ex.args[1] == :(kernel!(mode,out,s,f,a,b,scratch)))
    upper = only(ex for ex in kernel.args[end].args if Meta.isexpr(ex, :if) &&
        ex.args[1] == :(isnothing(order))).args[end].args
    i = only(findall(==(:(upper!(mode,upper_data,f.upper,columns,order,sx,sy))), upper))
    upper[i] = :(Main.PairedUpperKernel.physical!(mode,upper_data,f.upper,columns,order,sx,sy))
    return kernel
end

function install!()
    Main.PAIR_LAYOUT_INTERLEAVED || return nothing
    Base.include(Main, joinpath(@__DIR__, "kernel.jl"))
    path = joinpath(@__DIR__, "../../ft-ftran-history-integrated/reproduce/paired.jl")
    Core.eval(Main.PackedPair, kernel_definition(path))
    INSTALLED[] = true
    return nothing
end

function worker(ex)
    if Meta.isexpr(ex, :function) && ex.args[1] == :(main())
        body = ex.args[end].args
        i = findlast(==(:(persist(OUTPUT, d))), body)
        insert!(body, i, :(d["paired_upper_single_diagonal_check"] = Main.PairedUpperDiagonal.INSTALLED[]))
    elseif Meta.isexpr(ex, :try) && occursin("invokelatest(main)", string(ex.args[1]))
        body = ex.args[1].args
        i = only(findall(==(:(Main.UpperRefreshBuffer.install_refactor!())), body))
        insert!(body, i+1, :(Main.PairedUpperDiagonal.install!()))
    end
    return ex
end

function map_buffer(ex)
    Meta.isexpr(ex, :module) && ex.args[2] === :UpperRefreshBuffer || return ex
    method = only(x for x in ex.args[end].args if Meta.isexpr(x, :function) && x.args[1] == :(worker(ex)))
    body = method.args[end].args
    @assert last(body) == :(return ex)
    body[end] = :(return Main.PairedUpperDiagonal.worker(ex))
    return ex
end

function entry(ex)
    if ex == :(include("upper-buffer.jl"))
        path = joinpath(PREVIOUS, "upper-buffer.jl")
        return :(Base.include(Main.PairedUpperDiagonal.map_buffer, Main, $path))
    end
    return ex
end
end
