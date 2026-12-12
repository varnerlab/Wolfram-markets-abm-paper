# nine seats by hand, every attention weight 1.0, no news, 5 colors and 5 bins -
function handmarket(rounding)
    graph = MySocialGraphModel()
    graph.kind = RandomSocialGraph()
    graph.followed = [[2, 3, 4, 5], Int64[], Int64[], Int64[], Int64[], [7], Int64[], [9], Int64[]]
    graph.attention = [fill(1.0, length(f)) for f in graph.followed]
    dealer = build(MyDealerModel, (price = 100.0, depth = 5.0, number_of_traders = 9, limit_per_trader = 10 / 225))
    mix = build(MyEntryMixModel, (colors = 5, bins = 5, maxstep = 1, lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0))
    market = build(MySocialMarketModel, (graph = graph, dealer = dealer, entrymix = mix, colors = 5, bins = 5, maxstep = 1, news = 0.0,
        patience = 5, activity = 0.1, windows = (10.0, 40.0), bands = (1.0, 2.0), cash = 1000.0, holdings = 10,
        exitrule = NoExit(), rounding = rounding, reading = ReadColors(), fill = FillAtAnyPrice(), seed = 1))
    market.rules .= rulenumber([-1, -1, 0, 1, 1], 1)   # every seat, every middle color: follow the bin
    market.colors .= 0
    return market
end

@testset "one step with colors read, by hand" begin
    for (rounding, expected) in ((RoundHalfAwayFromZero(), 1), (RoundHalfTowardZero(), 0))
        market = handmarket(rounding)
        market.lastcolors = [0, 2, 0, 0, 0, 0, 2, 0, 0]    # seat 2 at the Buy end; seat 7 shows 2; seat 9 shows 0
        orders = fill(0, 9)
        SocialGraphMarkets._updatesocial!(market, orders, nothing)
        @test market.colors[1] == expected     # the sum 2 of at most 8: the value 0.5, bin 1 away from 0, bin 0 toward 0
        @test market.colors[6] == 1            # the sum 2 of at most 2: bin 2, Buy signal
        @test market.colors[8] == 0            # the followed seat shows 0: bin 0, Hold signal
        @test market.colors[2] == 0            # a trader who follows no one has bin 0
    end
end

@testset "the shown colors after a step" begin
    market = smallmarket(N = 256, bins = 5, reading = ReadColors(), rounding = RoundHalfAwayFromZero(), exitrule = RandomTurnover(0.05))
    K = 2
    for t in 1:40
        step!(market, t)
        for i in 1:256
            if (market.born[i] == t)
                @test market.lastcolors[i] == 0
            elseif (market.pricesensitive[i] == true)
                @test market.lastcolors[i] == K * market.lastorders[i]
            else
                @test market.lastcolors[i] == market.colors[i]
            end
        end
    end
    @test length(binshares(market)) == 5 && sum(binshares(market)) ≈ 1.0
end

@testset "the bin shares with colors read, by hand" begin
    # a 16-trader grid on which every trader follows 4 traders, every player social, 5 colors (K = 2) and 5 bins (B = 2) -
    market = smallmarket(N = 16, kind = GridSocialGraph(), bins = 5, reading = ReadColors(), rounding = RoundHalfAwayFromZero(),
        mix = (lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0))
    @test all(market.pricesensitive .== false)
    market.lastcolors .= 0
    market.lastorders .= 0

    # seat 6 shows color 2 and the intention 0: each of its 4 followers has the sum 2 of at most 8, the value 0.5, which
    # rounds away from 0 to bin 1; the intentions read would give bin 0 to every player -
    market.lastcolors[6] = 2
    market.lastorders[6] = 0
    @test binshares(market) == [0.0, 0.0, 0.75, 0.25, 0.0]

    # seat 6 shows color 1: each of its followers has the value 0.25, which rounds to bin 0 -
    market.lastcolors[6] = 1
    @test binshares(market) == [0.0, 0.0, 1.0, 0.0, 0.0]
end

@testset "at three colors the two readings give the same run" begin
    # with K = 1, the color that a trader shows equals its intention, and S = 1 in both readings -
    a = simulate(smallmarket(N = 256, seed = 5, colors = 3, reading = ReadColors()), 100).record
    b = simulate(smallmarket(N = 256, seed = 5, colors = 3, reading = ReadIntentions()), 100).record
    @test isequal(a, b)
end

@testset "at five colors the two readings give different runs" begin
    a = simulate(smallmarket(N = 256, seed = 5, colors = 5, reading = ReadColors()), 100).record
    b = simulate(smallmarket(N = 256, seed = 5, colors = 5, reading = ReadIntentions()), 100).record
    @test !isequal(a, b)
end
