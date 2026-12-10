# ------------------------------------------------------------------------------------------------ #
# test_pilothelpers.jl
#
# Tests the helpers that every pilot script shares, from `studies/src/Pilots.jl`, on values chosen by
# hand. Included by `studies/test/runtests.jl`.
# ------------------------------------------------------------------------------------------------ #

@testset "pilot helpers" begin

    # the last part of a phase, with at least one step
    @test lastpart(10000, 10000, 10) == 9001:10000
    @test lastpart(20000, 10000, 10) == 19001:20000
    @test lastpart(100, 5, 10) == 100:100
    @test lastpart(25000, 18000, 5) == 21401:25000

    # the mean and the median over a window, for real and whole numbers
    values = [1.0, 2.0, 3.0, 10.0, 100.0]
    @test windowmean(values, 2:4) == 5.0
    @test windowmedian(values, 2:4) == 3.0
    @test windowmedian(values, 1:4) == 2.5
    @test windowmean([1, 2, 6], 1:3) == 3.0
    @test_throws BoundsError windowmean(values, 4:6)

    # the mean of a column of the bins table over the rows whose step lies in a window
    bins = DataFrame(step = [100, 200, 300], nonzero = [0.1, 0.2, 0.4], zero = [0.9, 0.8, 0.6])
    @test binsmean(bins, :nonzero, 150:300) ≈ 0.3
    @test binsmean(bins, :zero, 100:100) == 0.9
    @test binsmean(bins, :nonzero, 1:1000) ≈ 0.7 / 3
    @test_throws ArgumentError binsmean(bins, :nonzero, 201:299)
    @test_throws ArgumentError binsmean(bins, :sell4, 100:300)

    # the thread check passes on 4 threads, and the command line asks for a smoke run or the full pilot
    @test checkthreads() === nothing
    @test issmoke(["smoke"]) == true
    @test issmoke(String[]) == false
    @test_throws ArgumentError issmoke(["smok"])
    @test_throws ArgumentError issmoke(["smoke", "smoke"])

    # the text of a number in a case name
    @test numberlabel(2.0) == "2"
    @test numberlabel(0.0) == "0"
    @test numberlabel(-0.5) == "-0.5"
    @test numberlabel(0.05) == "0.05"

    # a saved case matches its case
    s = merge(baselinesettings(), (side = 16, conformity = 2.0, cash = 300.0, holdings = 3))
    case = (name = "check", settings = s, phases = [(steps = 30,), (steps = 30, lean = -0.5)], snapshots = Int64[])
    folder = mktempdir()
    runcases([case], folder; binevery = 10)
    loaded = loadcase(joinpath(folder, "check"))
    @test checksavedcase(loaded, case) === nothing

    # a changed setting, a changed phase, a missing phase field, or another number of phases does not match
    @test_throws ArgumentError checksavedcase(loaded, merge(case, (settings = merge(s, (lean = 0.5,)),)))
    @test_throws ArgumentError checksavedcase(loaded, merge(case, (settings = merge(s, (windows = (10.0, 41.0),)),)))
    otherlean = [(steps = 30,), (steps = 30, lean = 0.5)]
    @test_throws ArgumentError checksavedcase(loaded, merge(case, (phases = otherlean,)))
    @test_throws ArgumentError checksavedcase(loaded, merge(case, (phases = [(steps = 30,), (steps = 30,)],)))
    @test_throws ArgumentError checksavedcase(loaded, merge(case, (phases = [(steps = 60,)],)))

    # a record without one row per step does not match
    @test_throws ArgumentError checksavedcase(merge(loaded, (record = loaded.record[1:59, :],)), case)
end
