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
        @test loadcase(joinpath(out, "r$(r)")).record == runcase(withreplicate(s, r), [(steps = 100,)]; binevery = 50).record
    end
    @test runcases(cases, out; binevery = 50) == 0           # every case is done
    rm(joinpath(out, "r3", "done"))
    @test runcases(cases, out; binevery = 50) == 1           # a case without its done file runs again
    @test_throws ArgumentError runcases(vcat(cases, cases[1:1]), mktempdir())
    @test length(codecommit()) >= 40
end
