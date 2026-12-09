using Test

module JS
@inline _timed_simplex(f, workspace, label) = f()
end

include("btran-monitor.jl")
using .FTBtranMonitor

workspace(pivot, cycle, age) = (iterations=pivot, refactorizations=cycle,
    progress=(iteration_offset=1000,refactorization_offset=3),
    factorization=(updates=Base.OneTo(age),))

@testset "Passive correction monitor" begin
    @test isempty(FTBtranMonitor.report()["cycles"])
    FTBtranMonitor.start!()
    for i in 1:105
        w = workspace(i,0,i)
        @test FTBtranMonitor.timed(()->17,w,false)==17
        if i >= 51
            @test FTBtranMonitor.timed(()->23,w,true)==23
            i == 100 && @test FTBtranMonitor.timed(()->31,w,true)==31
        end
        FTBtranMonitor.commit!(w)
    end
    FTBtranMonitor.timed(()->0,workspace(106,0,105),true)
    FTBtranMonitor.commit!(workspace(106,1,1))
    FTBtranMonitor.stop!()
    a,b = FTBtranMonitor.report()["cycles"]
    @test (a["cycle"],b["cycle"])==(4,5)
    @test (a["pivots"],b["pivots"])==(105,1)
    @test (a["corrected_pivots"],b["corrected_pivots"])==(55,0)
    @test (a["correction_solves"],b["correction_solves"])==(57,0)
    @test a["peak_in_last_100"]==55
    @test (a["first_alarm_pivot"],a["first_alarm_age"])==(1100,99)
    @test a["samples"]==a["samples_before_alarm"]==3
    @test a["sample_ns"]>0
    @test b["first_alarm_pivot"]==0 && b["first_alarm_age"]==-1
    @test FTBtranMonitor.report()["cycles"]==[a,b]

    FTBtranMonitor.start!()
    for i in 1:15
        FTBtranMonitor.timed(()->1,workspace(i,0,i),true)
    end
    @test_throws ErrorException FTBtranMonitor.timed(()->error("solve failed"),workspace(16,0,16),true)
    FTBtranMonitor.stop!()
    @test only(FTBtranMonitor.report()["cycles"])["samples"]==1
    FTBtranMonitor.commit!(workspace(17,0,17))
    @test only(FTBtranMonitor.report()["cycles"])["pivots"]==0

    FTBtranMonitor.start!()
    FTBtranMonitor.stop!()
    @test isempty(FTBtranMonitor.report()["cycles"])
end
