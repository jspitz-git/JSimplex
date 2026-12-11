module UpperScreen

function profile_packed(ex)
    body = ex.args[end].args
    branch = only(x for x in body if Meta.isexpr(x,:if) && x.args[1] == :(isnothing(order)))
    upper = branch.args[end].args
    i = only(findall(==(:(upper!(mode,upper_data,f.upper,columns,order,sx,sy))),upper))
    insert!(upper,i,:(Main.DiagonalScreen.sample!(mode,upper_data,f,columns,order,sx,sy)))
    return ex
end

function install!()
    Base.include(Main,joinpath(@__DIR__,"upper.jl"))
    packed = only(x for x in Meta.parseall(read(joinpath(pwd(),
        "diagnostics/ft-ftran-history-integrated/reproduce/paired.jl"),String)).args if Meta.isexpr(x,:module))
    kernel = only(x for x in packed.args[end].args if Meta.isexpr(x,:function) &&
        x.args[1] == :(kernel!(mode,out,s,f,a,b,scratch)))
    ex = Base.invokelatest(Main.ForwardProfile.profile_packed!,profile_packed(kernel))
    Core.eval(Main.PackedPair,ex)
    Base.invokelatest(() -> Main.DiagonalScreen.FIXTURES[] = Main.DiagonalScreen.fixture!())
    return nothing
end

function map_profile(ex)
    Meta.isexpr(ex,:module) && ex.args[2]===:ForwardProfile || return ex
    body = ex.args[end].args
    # Keep the original integration and instrument only the diagnostic replay.
    installer = only(x for x in body if Meta.isexpr(x,:function) && x.args[1] == :(install!()))
    insert!(installer.args[end].args,length(installer.args[end].args),:(Main.UpperScreen.install!()))
    report = only(x for x in body if Meta.isexpr(x,:function) && x.args[1] == :(report()))
    orig = only(x for x in report.args[end].args if Meta.isexpr(x,:return))
    orig.args[1] = :(merge($(orig.args[1]), Dict("upper_screen"=>Main.DiagonalScreen.report())))
    return ex
end
end

Base.include(UpperScreen.map_profile,Main,joinpath(pwd(),"diagnostics/ft-forward-phase-profile/profile.jl"))
