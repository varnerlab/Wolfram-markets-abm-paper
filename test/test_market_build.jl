@testset "dealer" begin
    dealer = build(MyDealerModel, (price = 100.0, depth = 5.0, number_of_traders = 225, limit_per_trader = 10 / 225))
    @test dealer.shares == 1125.0 && dealer.cash == 112500.0 && dealer.limit == 10
    @test dealerprice(dealer) == 100.0
    @test build(MyDealerModel, (price = 100.0, depth = 5.0, number_of_traders = 9, limit_per_trader = 0.001)).limit == 1
end

@testset "market build" begin
    market = smallmarket()
    @test size(market.rules) == (1024, 3)
    @test all(r -> 0 <= r <= 19682, market.rules)
    @test all(==(0), market.colors) && all(==(0), market.lastorders) && all(==(0), market.born)
    @test all(==(1000.0), market.cash) && all(==(10), market.holdings)
    @test 0.04 < sum(market.pricesensitive) / 1024 < 0.14            # about 20 / 225 = 0.089
    @test market.rules == smallmarket().rules                         # a seed repeats
    @test market.rules != smallmarket(seed = 2).rules
    @test isempty(market.buyqueue) && isempty(market.sellqueue) && market.steps == 0
    @test_throws ArgumentError smallmarket(exitrule = RandomTurnover(1.5))
    @test_throws ArgumentError smallmarket(mix = (colors = 3, bins = 9, lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0))   # the market has 5 colors
end

@testset "the market keeps its own copy of the dealer" begin
    @test build(MyDealerModel, (price = 100.0, depth = 5.0, number_of_traders = 225, limit_per_trader = 10 / 225)).number_of_traders == 225
    graph = build(MySocialGraphModel, (kind = PreferentialSocialGraph(), number_of_traders = 1024, mean_followed = 4, attention = (0.5, 1.0), rewire = 0.1, seed = 1))
    mix = build(MyEntryMixModel, (colors = 5, bins = 9, maxstep = 1, lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 20 / 225))
    marketsettings(dealer) = (graph = graph, dealer = dealer, entrymix = mix, colors = 5, bins = 9, maxstep = 1, news = 0.01, patience = 5, activity = 0.1,
        windows = (10.0, 40.0), bands = (1.0, 2.0), cash = 1000.0, holdings = 10, exitrule = NoExit(), rounding = RoundHalfTowardZero(), reading = ReadIntentions(), fill = FillAtAnyPrice(), seed = 1)
    small = build(MyDealerModel, (price = 100.0, depth = 5.0, number_of_traders = 225, limit_per_trader = 10 / 225))
    @test_throws ArgumentError build(MySocialMarketModel, marketsettings(small))         # a dealer for 225 traders, a graph of 1,024
    @test occursin("225", errormessage(() -> build(MySocialMarketModel, marketsettings(small))))
    dealer = build(MyDealerModel, (price = 100.0, depth = 5.0, number_of_traders = 1024, limit_per_trader = 10 / 225))
    m1 = build(MySocialMarketModel, marketsettings(dealer))
    m2 = build(MySocialMarketModel, marketsettings(dealer))
    @test m1.dealer !== dealer && m2.dealer !== m1.dealer
    # A step containing only Sell orders gives the first dealer a known change in inventory.
    step!(m1, 1; panic = trues(1024))
    @test m1.dealer.shares == dealer.shares + dealer.limit
    @test dealerprice(m1.dealer) < 100.0
    @test dealerprice(m2.dealer) == 100.0 && dealerprice(dealer) == 100.0                # the second market and the dealer are unchanged
    @test (m2.dealer.cash, m2.dealer.shares, m2.dealer.limit, m2.dealer.number_of_traders) == (dealer.cash, dealer.shares, dealer.limit, 1024)
end

@testset "news and activity are numbers from 0 to 1" begin
    graph = build(MySocialGraphModel, (kind = GridSocialGraph(), number_of_traders = 16, mean_followed = 4, attention = (0.5, 1.0), rewire = 0.1, seed = 1))
    dealer = build(MyDealerModel, (price = 100.0, depth = 5.0, number_of_traders = 16, limit_per_trader = 10 / 225))
    mix = build(MyEntryMixModel, (colors = 5, bins = 9, maxstep = 1, lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0))
    base = (graph = graph, dealer = dealer, entrymix = mix, colors = 5, bins = 9, maxstep = 1, news = 0.01, patience = 5, activity = 0.1, windows = (10.0, 40.0),
        bands = (1.0, 2.0), cash = 1000.0, holdings = 10, exitrule = NoExit(), rounding = RoundHalfTowardZero(), reading = ReadIntentions(), fill = FillAtAnyPrice(), seed = 1)
    for bad in (NaN, Inf, -0.1, 1.5)
        @test_throws ArgumentError build(MySocialMarketModel, merge(base, (news = bad,)))
        @test_throws ArgumentError build(MySocialMarketModel, merge(base, (activity = bad,)))
    end
    @test occursin("news", errormessage(() -> build(MySocialMarketModel, merge(base, (news = NaN,)))))
    @test occursin("activity", errormessage(() -> build(MySocialMarketModel, merge(base, (activity = NaN,)))))
    market = build(MySocialMarketModel, merge(base, (news = 0.0, activity = 1.0)))   # the ends of the range are allowed
    @test market.news == 0.0 && market.activity == 1.0
end

@testset "the market builder rejects NaN, Inf, and -Inf" begin
    graph = build(MySocialGraphModel, (kind = GridSocialGraph(), number_of_traders = 16, mean_followed = 4, attention = (0.5, 1.0), rewire = 0.1, seed = 1))
    dealer = build(MyDealerModel, (price = 100.0, depth = 5.0, number_of_traders = 16, limit_per_trader = 10 / 225))
    mix = build(MyEntryMixModel, (colors = 5, bins = 9, maxstep = 1, lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0))
    base = (graph = graph, dealer = dealer, entrymix = mix, colors = 5, bins = 9, maxstep = 1, news = 0.01, patience = 5, activity = 0.1, windows = (10.0, 40.0),
        bands = (1.0, 2.0), cash = 1000.0, holdings = 10, exitrule = NoExit(), rounding = RoundHalfTowardZero(), reading = ReadIntentions(), fill = FillAtAnyPrice(), seed = 1)
    for bad in (NaN, Inf, -Inf)
        @test_throws ArgumentError build(MySocialMarketModel, merge(base, (exitrule = RandomTurnover(bad),)))
        @test_throws ArgumentError build(MySocialMarketModel, merge(base, (cash = bad,)))
        @test_throws ArgumentError build(MySocialMarketModel, merge(base, (holdings = bad,)))
        @test_throws ArgumentError build(MySocialMarketModel, merge(base, (patience = bad,)))
        @test_throws ArgumentError build(MySocialMarketModel, merge(base, (windows = (10.0, bad),)))
        @test_throws ArgumentError build(MySocialMarketModel, merge(base, (windows = (bad, 40.0),)))
        @test_throws ArgumentError build(MySocialMarketModel, merge(base, (bands = (1.0, bad),)))
        @test_throws ArgumentError build(MySocialMarketModel, merge(base, (bands = (bad, 2.0),)))
    end
    @test occursin("NaN", errormessage(() -> build(MySocialMarketModel, merge(base, (exitrule = RandomTurnover(NaN),)))))
    @test occursin("NaN", errormessage(() -> build(MySocialMarketModel, merge(base, (cash = NaN,)))))
    @test occursin("Inf", errormessage(() -> build(MySocialMarketModel, merge(base, (windows = (10.0, Inf),)))))
    @test_throws ArgumentError build(MySocialMarketModel, merge(base, (cash = -1.0,)))
    @test_throws ArgumentError build(MySocialMarketModel, merge(base, (holdings = -1,)))
    @test_throws ArgumentError build(MySocialMarketModel, merge(base, (patience = 0,)))
    market = build(MySocialMarketModel, merge(base, (exitrule = RandomTurnover(1.0), cash = 0.0, holdings = 0, patience = 1)))   # the ends of each range are allowed
    @test market.exitrule.chance == 1.0 && market.startcash == 0.0 && market.startholdings == 0 && market.patience == 1
end

@testset "the dealer builder rejects NaN, Inf, and -Inf" begin
    base = (price = 100.0, depth = 5.0, number_of_traders = 225, limit_per_trader = 10 / 225)
    for bad in (NaN, Inf, -Inf)
        @test_throws ArgumentError build(MyDealerModel, merge(base, (price = bad,)))
        @test_throws ArgumentError build(MyDealerModel, merge(base, (depth = bad,)))
        @test_throws ArgumentError build(MyDealerModel, merge(base, (limit_per_trader = bad,)))
    end
    for name in (:price, :depth, :limit_per_trader)
        @test occursin("NaN", errormessage(() -> build(MyDealerModel, merge(base, NamedTuple{(name,)}((NaN,))))))
    end
    @test_throws ArgumentError build(MyDealerModel, merge(base, (price = 0.0,)))
    @test_throws ArgumentError build(MyDealerModel, merge(base, (depth = 0.001,)))    # fewer than one share for the dealer
    @test_throws ArgumentError build(MyDealerModel, merge(base, (limit_per_trader = -0.1,)))
    @test build(MyDealerModel, merge(base, (limit_per_trader = 0.0,))).limit == 1      # a limit of 0 per trader still fills one order
end

@testset "bands and windows" begin
    for bands in ((2.0, 1.0), (-1.0, -0.5), (-0.5, 1.0), (NaN, 1.0))
        @test_throws ArgumentError smallmarket(bands = bands)
    end
    @test occursin("(2.0, 1.0)", errormessage(() -> smallmarket(bands = (2.0, 1.0))))
    @test all(==(0.0), smallmarket(bands = (0.0, 0.0)).band)                              # a band width of 0 is allowed
    @test all(b -> 1.0 <= b <= 2.0, smallmarket(bands = (1, 2)).band)                   # whole numbers work
    for windows in ((40.0, 10.0), (0.5, 10.0), (NaN, 10.0))
        @test_throws ArgumentError smallmarket(windows = windows)
    end
    @test occursin("(40.0, 10.0)", errormessage(() -> smallmarket(windows = (40.0, 10.0))))
end

@testset "a market at 5 bins" begin
    market = smallmarket(N = 64, bins = 5)
    @test market.number_of_bins == 5
    @test all(0 .<= market.rules .< 243)
    SocialGraphMarkets._enter!(market, 3, 9)
    other = Xoshiro(0)
    Random.seed!(other, (UInt128(market.entryseed) << 64) + (UInt128(3) << 32) + UInt128(9))
    for _ in 1:(1 + 5 * 3 + 2); rand(other); end                         # 1 + bins ⋅ (colors - 2) + 2 draws
    @test rand(market.entryrng) == rand(other)
    record = simulate(market, 50).record
    @test size(record, 1) == 50
    shares = binshares(market)
    @test length(shares) == 5 && sum(shares) ≈ 1.0
    nine = build(MyEntryMixModel, (colors = 5, bins = 9, maxstep = 1, lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0))
    @test occursin("bins", errormessage(() -> setentrymix!(market, nine)))
    @test occursin("bins", errormessage(() -> build(MySocialMarketModel, (graph = market.graph, dealer = market.dealer, entrymix = nine, colors = 5, bins = 5, maxstep = 1, news = 0.01,
        patience = 5, activity = 0.1, windows = (10.0, 40.0), bands = (1.0, 2.0), cash = 1000.0, holdings = 10, exitrule = NoExit(), rounding = RoundHalfTowardZero(), reading = ReadIntentions(), fill = FillAtAnyPrice(), seed = 1))))
    @test traderpolicy(market, 1).bins == 5
end

@testset "a market at 39 bins, the largest number of bins" begin
    market = smallmarket(N = 256, bins = 39)
    @test market.number_of_bins == 39
    @test all(0 .<= market.rules .<= 3^39 - 1)                          # every rule number fits the 39 bins
    record = simulate(market, 20).record
    @test size(record, 1) == 20
    shares = binshares(market)                                          # one share for each bin from -19 to 19
    @test length(shares) == 39 && sum(shares) ≈ 1.0
    @test traderpolicy(market, 1).bins == 39
end

@testset "the largest step of a market" begin
    market = smallmarket(bins = 5, maxstep = 2)
    @test market.maxstep == 2 && market.powers == [1, 5, 25, 125, 625, 3125] && all(r -> 0 <= r < 3125, market.rules)
    @test traderpolicy(market, 1).maxstep == 2
    run = simulate(market, 50)
    @test size(run.record, 1) == 50
    @test_throws ArgumentError smallmarket(colors = 3, maxstep = 2)
    @test_throws ArgumentError smallmarket(bins = 29, maxstep = 2)
    other = build(MyEntryMixModel, (colors = 5, bins = 5, maxstep = 1, lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0))
    @test_throws ArgumentError setentrymix!(market, other)                     # the entry mix has another largest step
    small = smallmarket(bins = 5, maxstep = 1, mix = (lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0))
    small.rules .= 2930                                                         # a rule number of the largest step 2, in every seat
    small.colors .= 0                                                           # every player is social and at a middle color
    @test_throws ArgumentError SocialGraphMarkets._updatesocial!(small, fill(0, 1024), nothing)
end

@testset "the market builder checks the largest step" begin
    graph = build(MySocialGraphModel, (kind = GridSocialGraph(), number_of_traders = 16, mean_followed = 4, attention = (0.5, 1.0), rewire = 0.1, seed = 1))
    dealer = build(MyDealerModel, (price = 100.0, depth = 5.0, number_of_traders = 16, limit_per_trader = 10 / 225))
    one = build(MyEntryMixModel, (colors = 5, bins = 5, maxstep = 1, lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0))
    two = build(MyEntryMixModel, (colors = 5, bins = 5, maxstep = 2, lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0))
    base = (graph = graph, dealer = dealer, entrymix = two, colors = 5, bins = 5, maxstep = 2, news = 0.01, patience = 5, activity = 0.1, windows = (10.0, 40.0),
        bands = (1.0, 2.0), cash = 1000.0, holdings = 10, exitrule = NoExit(), rounding = RoundHalfTowardZero(), reading = ReadIntentions(), fill = FillAtAnyPrice(), seed = 1)
    @test build(MySocialMarketModel, base).maxstep == 2
    @test_throws ArgumentError build(MySocialMarketModel, merge(base, (entrymix = one,)))   # the entry mix has the largest step 1, the market 2
    @test occursin("largest step", errormessage(() -> build(MySocialMarketModel, merge(base, (entrymix = one,)))))
    @test_throws ArgumentError build(MySocialMarketModel, merge(base, (maxstep = 0,)))
    @test_throws ArgumentError build(MySocialMarketModel, merge(base, (maxstep = 4,)))       # above 2K - 1 = 3
end
