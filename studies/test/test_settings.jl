@testset "settings" begin
    s = baselinesettings()
    @test s.side == 256 && s.kind == "preferential" && s.exit == "empty"
    @test s.colors == 5 && s.bins == 9 && s.maxstep == 1
    @test s.cash == 1000.0 && s.holdings == 10 && s.pricesensitive == 20 / 225
    @test s.news == 0.01 && s.turnover == 0.001 && s.limit_per_trader == 10 / 225

    @test graphkind("grid") isa GridSocialGraph
    @test graphkind("smallworld") isa SmallWorldSocialGraph
    @test exitrule("closed", 0.001) isa NoExit
    @test exitrule("turnover", 0.001) == RandomTurnover(0.001)
    @test binrounding("down") isa RoundHalfDown
    @test binrounding("away") isa RoundHalfAwayFromZero
    @test readingrule("color") isa ReadColors
    @test readingrule("intention") isa ReadIntentions
    @test_throws ArgumentError readingrule("colour")
    @test fillrule("limit", 0.002, 1.0) == LimitPriceFill(0.002)
    @test fillrule("chance", 0.0, 0.4) == ChanceFill(0.4)
    @test fillrule("any", 0.0, 1.0) isa FillAtAnyPrice
    @test_throws ArgumentError fillrule("market", 0.0, 1.0)
    @test_throws ArgumentError graphkind("ring")
    @test_throws ArgumentError exitrule("open", 0.001)

    small = merge(withreplicate(s, 3), (side = 16,))
    @test small.graphseed == 3 && small.seed == 3
    market = buildmarket(small)
    @test length(market.cash) == 256
    @test dealerprice(market.dealer) == 100.0
    @test market.dealer.limit == 11          # max(1, round(256 * 10 / 225))
    @test market.exitrule isa ExitWhenEmpty

    # the same settings give the same run as a market built by hand
    graph = build(MySocialGraphModel, (kind = PreferentialSocialGraph(), number_of_traders = 256,
        mean_followed = 4, attention = (0.5, 1.0), rewire = 0.1, seed = 3))
    dealer = build(MyDealerModel, (price = 100.0, depth = 5.0, number_of_traders = 256, limit_per_trader = 10 / 225))
    mix = build(MyEntryMixModel, (colors = 5, bins = 9, maxstep = 1, lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 20 / 225))
    byhand = build(MySocialMarketModel, (graph = graph, dealer = dealer, entrymix = mix, colors = 5, bins = 9, maxstep = 1, news = 0.01,
        patience = 5, activity = 0.1, windows = (10.0, 40.0), bands = (1.0, 2.0), cash = 1000.0, holdings = 10,
        exitrule = ExitWhenEmpty(), rounding = RoundHalfTowardZero(), reading = ReadIntentions(), fill = FillAtAnyPrice(), seed = 3))
    @test simulate(market, 50; leavers = false).record == simulate(byhand, 50; leavers = false).record

    # the setting maxstep reaches the market
    wide = buildmarket(merge(baselinesettings(), (side = 16, bins = 5, maxstep = 2)))
    @test wide.maxstep == 2
end
