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

    # the growth rates of the steps of a window; step 1 has no price before it, so its window starts at step 2
    price = [100.0, 110.0, 99.0, 99.0, 198.0]
    @test windowrates(price, 3:5) == [log(99.0 / 110.0), 0.0, log(2.0)]
    @test windowrates(price, 1:2) == [log(1.1)]
    @test windowrates(price, 1:5) == growthrates(price)
    @test windowrates(price, 4:4) == [0.0]
    @test isempty(windowrates(price, 1:1)) == true
    @test windowrates(price, 3:5) isa Vector{Float64}
    @test_throws BoundsError windowrates(price, 4:6)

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

    # the words that a plot uses for each kind of social graph, and any other name unchanged
    @test graphwords("grid") == "grid graph"
    @test graphwords("random") == "random graph"
    @test graphwords("preferential") == "preferential-attachment graph"
    @test graphwords("smallworld") == "small-world graph"
    @test graphwords("ring") == "ring"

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

    # the key of a row: a string becomes a String, a whole number an Int64, and any other real number a Float64
    @test factorkey((SubString("base-x", 1, 4), Int32(2), 0.5, 2.0f0)) === ("base", 2, 0.5, 2.0)
    @test typeof(factorkey((SubString("base-x", 1, 4), Int32(2), 0.5, 2.0f0))) == Tuple{String, Int64, Float64, Float64}

    # the row of each combination of factors, and one value of the table, or missing for an absent combination
    table = DataFrame(budget = ["base", "base", "c500", "c500"], h = [-0.5, 0.0, -0.5, -0.5], J = [0.0, 2.0, 0.0, 0.0],
        r = [1, 1, 1, 2], level = [100.0, 90.0, 50.0, 55.0], step = [7, 8, 9, 10])
    columns = [:budget, :h, :J, :r]
    index = factorindex(table, columns)
    @test length(index) == 4
    @test index[("base", -0.5, 0.0, 1)] == 1
    @test index[("c500", -0.5, 0.0, 2)] == 4
    @test factorvalue(table, index, ("base", 0.0, 2.0, 1), :level) == 90.0
    @test factorvalue(table, index, ("c500", -0.5, 0.0, 2), :level) == 55.0
    @test ismissing(factorvalue(table, index, ("c500", 0.5, 0.0, 2), :level))
    @test factorvalue(table, index, ("c500", -0.5, 0.0, 1), :step) === 9.0
    @test factorvalue(table, index, (SubString("c500", 1, 4), -0.5, 0.0, Int32(1)), :level) == 50.0

    # a table read back from a CSV file gives the same keys, with the same types
    path = joinpath(mktempdir(), "table.csv")
    CSV.write(path, table)
    back = CSV.read(path, DataFrame)
    backindex = factorindex(back, columns)
    @test backindex == index
    @test all([typeof(key) == Tuple{String, Float64, Float64, Int64} for key in keys(backindex)])
    @test factorvalue(back, backindex, ("base", 0.0, 2.0, 1), :level) == 90.0

    # two rows with the same factors, or a column that the table lacks, stop with an error
    @test_throws ArgumentError factorindex(vcat(table, table[1:1, :]), columns)
    @test_throws ArgumentError factorindex(table, [:budget, :q])
    @test_throws ArgumentError factorvalue(table, index, ("base", -0.5, 0.0, 1), :ratio)
end
