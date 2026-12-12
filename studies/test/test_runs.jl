@testset "runs" begin
    s = merge(baselinesettings(), (side = 16, exit = "turnover", turnover = 0.05))

    # a run in pieces equals the run in one call
    result = runcase(s, [(steps = 120,)]; binevery = 50)
    @test result.record == simulate(buildmarket(s), 120; leavers = false).record
    @test result.bins.step == [50, 100, 120]
    @test all(result.bins.nonzero .≈ 1 .- result.bins.zero)
    @test size(result.colorcounts) == (120, 5)

    # a later phase changes the entry mix
    two = runcase(s, [(steps = 60,), (steps = 60, lean = -1.0)]; binevery = 50)
    market = buildmarket(s)
    first60 = simulate(market, 60; leavers = false).record
    setentrymix!(market, buildentrymix(merge(s, (lean = -1.0,))))
    last60 = simulate(market, 60; leavers = false).record
    @test two.record == vcat(first60, last60)
    @test two.bins.step == [50, 60, 100, 120]

    # a run and its control agree until the entry mix changes
    control = runcase(s, [(steps = 60,), (steps = 60,)]; binevery = 50)
    @test control.record[1:60, :] == two.record[1:60, :]
    @test control.record[61:120, :] != two.record[61:120, :]

    # a later phase changes the cash and the shares of new players
    fast = merge(s, (turnover = 0.5,))
    rich = runcase(fast, [(steps = 60,), (steps = 60, cash = 2000.0, holdings = 20)]; snapshots = [61])
    snapshot = rich.snapshots[1]
    @test snapshot.step == 61
    new = findall(==(0), snapshot.age)
    @test length(new) > 0
    @test all(snapshot.cash[new] .== 2000.0) && all(snapshot.holdings[new] .== 20)

    # save and load
    folder = mktempdir()
    case = (name = "two", settings = s, phases = [(steps = 60,), (steps = 60, lean = -1.0)], snapshots = Int64[])
    savecase(joinpath(folder, "two"), case, two, "abc1234")
    loaded = loadcase(joinpath(folder, "two"))
    @test loaded.record == two.record && loaded.bins == two.bins
    @test loaded.settings["side"] == 16 && loaded.settings["windows"] == [10.0, 40.0]
    @test phaseends(loaded.phases) == [60, 120]
    @test isfile(joinpath(folder, "two", "done"))
    @test occursin("abc1234", read(joinpath(folder, "two", "settings.toml"), String))

    # many cases on several threads equal the same cases one at a time
    cases = [(name = "r$(r)", settings = withreplicate(s, r), phases = [(steps = 100,)], snapshots = Int64[]) for r in 1:6]
    out = mktempdir()
    @test runcases(cases, out; binevery = 50) == 6
    for r in 1:6
        threaded = loadcase(joinpath(out, "r$(r)"))
        serial = runcase(withreplicate(s, r), [(steps = 100,)]; binevery = 50)
        @test threaded.record == serial.record
        @test threaded.bins == serial.bins
    end
    @test runcases(cases, out; binevery = 50) == 0           # every case is done
    rm(joinpath(out, "r3", "done"))
    @test runcases(cases, out; binevery = 50) == 1           # a case without its done file runs again
    @test_throws ArgumentError runcases(vcat(cases, cases[1:1]), mktempdir())
    @test length(codecommit()) >= 40

    # a phase with an unknown field or with no steps is rejected
    @test_throws ArgumentError runcase(s, [(steps = 60,), (steps = 60, news = 0.5)])
    @test_throws ArgumentError runcase(s, [(lean = -1.0,)])

    # the lean of a phase carries into the next phase
    three = runcase(s, [(steps = 40,), (steps = 40, lean = -1.0), (steps = 40,)]; binevery = 50)
    m3 = buildmarket(s)
    a = simulate(m3, 40; leavers = false).record
    setentrymix!(m3, buildentrymix(merge(s, (lean = -1.0,))))
    b = simulate(m3, 40; leavers = false).record
    c = simulate(m3, 40; leavers = false).record
    @test three.record == vcat(a, b, c)

    # phaseends reads in-memory phases
    @test phaseends([(steps = 60,), (steps = 60, lean = -1.0)]) == [60, 120]

    # a folder without done does not load, and a save over a finished folder loads
    rm(joinpath(folder, "two", "done"))
    @test_throws ArgumentError loadcase(joinpath(folder, "two"))
    savecase(joinpath(folder, "two"), case, two, "abc1234")
    savecase(joinpath(folder, "two"), case, result, "abc1234")
    again = loadcase(joinpath(folder, "two"))
    @test again.record == result.record && again.bins == result.bins
end

@testset "the table of bin shares at 5 and 9 bins" begin
    @test bincolumns(9) == [:sell4, :sell3, :sell2, :sell1, :zero, :buy1, :buy2, :buy3, :buy4]
    @test bincolumns(5) == [:sell2, :sell1, :zero, :buy1, :buy2]
    @test length(bincolumns(3)) == 3 && length(bincolumns(39)) == 39     # the two ends of the range of bins
    for bins in (1, 4, 41, 0, -3)                                        # fewer than 3, even, more than 39, zero, and negative
        @test_throws ArgumentError bincolumns(bins)
    end
    settings = merge(baselinesettings(), (side = 16, bins = 5, reading = "color", rounding = "away", fill = "limit", tolerance = 0.002))
    result = runcase(settings, [(steps = 120,)]; binevery = 50)
    @test propertynames(result.bins) == [:step, :sell2, :sell1, :zero, :buy1, :buy2, :nonzero]
    @test all(isapprox.(result.bins.nonzero, 1.0 .- result.bins.zero))
end

@testset "a case saved before the new settings still loads" begin
    settings = merge(baselinesettings(), (side = 16,))
    case = (name = "old", settings = settings, phases = [(steps = 120,)], snapshots = Int64[])
    folder = mktempdir()
    savecase(joinpath(folder, "old"), case, runcase(settings, case.phases; binevery = 50), "test")
    path = joinpath(folder, "old", "settings.toml")
    document = TOML.parsefile(path)
    for key in ("bins", "maxstep", "reading", "fill", "tolerance", "fillchance")
        delete!(document["settings"], key)                 # the file as the pilots of 2026-12-10 wrote it
    end
    f = open(path, "w"); TOML.print(f, document); close(f)
    loaded = loadcase(joinpath(folder, "old"))
    @test loaded.settings["bins"] == 9 && loaded.settings["maxstep"] == 1 && loaded.settings["reading"] == "intention" && loaded.settings["fill"] == "any"
    checksavedcase(loaded, case)                           # throws when the saved settings differ from the case
    @test propertynames(loaded.bins)[2] == :sell4
end

@testset "a case with the largest step 2 is saved and loaded" begin
    settings = merge(baselinesettings(), (side = 16, bins = 5, maxstep = 2))
    case = (name = "wide", settings = settings, phases = [(steps = 60,)], snapshots = Int64[])
    folder = mktempdir()
    result = runcase(settings, case.phases; binevery = 50)
    savecase(joinpath(folder, "wide"), case, result, "test")
    loaded = loadcase(joinpath(folder, "wide"))
    @test loaded.settings["maxstep"] == 2
    @test loaded.record == result.record
    checksavedcase(loaded, case)
end
