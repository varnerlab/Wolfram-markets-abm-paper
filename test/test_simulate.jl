@testset "a seed repeats a run" begin
    first = simulate(smallmarket(exitrule = ExitWhenEmpty()), 400)
    second = simulate(smallmarket(exitrule = ExitWhenEmpty()), 400)
    other = simulate(smallmarket(exitrule = ExitWhenEmpty(), seed = 2), 400)
    @test first.record == second.record && first.leavers == second.leavers && first.colorcounts == second.colorcounts
    @test first.record.price != other.record.price
end

@testset "records" begin
    run = simulate(smallmarket(), 300; snapshots = [1, 150, 300, 999])
    @test size(run.record, 1) == 300 && run.record.step == collect(1:300)
    @test size(run.colorcounts) == (300, 5)
    @test [s.step for s in run.snapshots] == [1, 150, 300]                 # step 999 is outside the run
    @test length(run.snapshots[2].colors) == 1024 && all(==(150), run.snapshots[2].age)
    @test all(0 .<= run.record.buyshare .<= 1) && all(0 .<= run.record.canbuy .<= 1)
    market = smallmarket()
    simulate(market, 100)
    more = simulate(market, 50)
    @test more.record.step == collect(101:150)                              # the run continues
end

@testset "a panic run matches its control before the panic" begin
    graph = build(MySocialGraphModel, (kind = PreferentialSocialGraph(), number_of_traders = 1024, mean_followed = 4, attention = (0.5, 1.0), rewire = 0.1, seed = 1))
    group = mostfollowed(graph, 10)
    quiet = simulate(smallmarket(), 400)
    panic = simulate(smallmarket(), 400; panicgroup = group, panicsteps = 201:250)
    @test quiet.record[1:200, :] == panic.record[1:200, :]
    @test sum(panic.record.sellshare[201:250]) > sum(quiet.record.sellshare[201:250])
    @test simulate(smallmarket(), 400; panicgroup = group, panicsteps = 900:950).record == quiet.record   # panic steps outside the run
end

@testset "entry mix" begin
    market = smallmarket(exitrule = RandomTurnover(0.01), mix = (lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0))
    before = simulate(market, 300)
    setentrymix!(market, build(MyEntryMixModel, (colors = 5, lean = -1.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0)))
    after = simulate(market, 600)
    @test after.record.meanlean[end] < before.record.meanlean[end] - 0.2   # the market drifts toward the Sell lean
    @test after.record.price[end] < before.record.price[end]
    @test traderpolicy(market, 1).rules[0] == market.rules[1, 2]
end

@testset "all or no price-sensitive traders" begin
    for q in (0.0, 1.0)
        run = simulate(smallmarket(mix = (lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = q)), 100)
        @test all(==(round(Int64, q * 1024)), run.record.pricesensitive)
        @test !any(isnan, run.record.meanlean) && !any(isnan, run.record.buyshare)   # a market with no social traders reports 0.0
    end
    market = smallmarket(mix = (lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 1.0))
    run = simulate(market, 10; panicgroup = [1, 2, 3], panicsteps = 5:10)
    @test all(==(-1), market.lastorders[1:3])                               # panicking price-sensitive traders intend to sell
    @test run.record.sells[5] >= 3                                          # and place Sell orders
end

@testset "the shares count the players who leave in the step" begin
    market = smallmarket(exitrule = ExitWhenEmpty(), mix = (lean = 0.0, conformity = 0.0, hold = 1000.0, pricesensitive = 0.0))   # every rule is all Hold
    market.news = 0.0
    market.holdings[1:10] .= 1
    run = simulate(market, 1; panicgroup = collect(1:10), panicsteps = 1:1)   # the ten panicking players sell their last share and leave
    @test run.record.sells[1] == 10 && run.record.left[1] == 10
    @test run.record.sellshare[1] == 10 / 1024 && run.record.buyshare[1] == 0.0
    @test run.colorcounts[1, 1] == 10 && sum(run.colorcounts[1, :]) == 1024
end

@testset "a continued run equals one run" begin
    m1 = smallmarket(exitrule = ExitWhenEmpty())
    m2 = smallmarket(exitrule = ExitWhenEmpty())
    a = simulate(m1, 100)
    b = simulate(m1, 50)
    c = simulate(m2, 150)
    @test vcat(a.record, b.record) == c.record
    @test vcat(a.colorcounts, b.colorcounts) == c.colorcounts
    @test vcat(a.leavers, b.leavers) == c.leavers
end

@testset "an empty panic group changes nothing" begin
    @test simulate(smallmarket(), 400; panicgroup = Int64[], panicsteps = 201:250).record == simulate(smallmarket(), 400).record
end

@testset "an entry mix with another number of colors" begin
    market = smallmarket()
    @test_throws ArgumentError setentrymix!(market, build(MyEntryMixModel, (colors = 7, lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0)))
end
