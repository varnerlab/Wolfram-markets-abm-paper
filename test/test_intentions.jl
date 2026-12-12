@testset "bin" begin
    for total in -4:4
        @test neighborhoodbin(total, 4, 4, RoundHalfTowardZero()) == total   # four followed: the bin is the sum
        @test neighborhoodbin(total, 4, 4, RoundHalfDown()) == total
    end
    @test neighborhoodbin(3, 8, 4, RoundHalfTowardZero()) == 1               # 1.5 rounds toward 0
    @test neighborhoodbin(-3, 8, 4, RoundHalfTowardZero()) == -1             # -1.5 rounds toward 0
    @test neighborhoodbin(3, 8, 4, RoundHalfDown()) == 1
    @test neighborhoodbin(-3, 8, 4, RoundHalfDown()) == -2                   # the L16a rounding sends a half toward Sell
    @test neighborhoodbin(1, 2, 4, RoundHalfTowardZero()) == 2
    @test neighborhoodbin(0, 0, 4, RoundHalfTowardZero()) == 0               # a trader who follows no one
    for followed in 1:12, total in -followed:followed
        @test neighborhoodbin(-total, followed, 4, RoundHalfTowardZero()) == -neighborhoodbin(total, followed, 4, RoundHalfTowardZero())
        @test -4 <= neighborhoodbin(total, followed, 4, RoundHalfDown()) <= 4
    end
end

@testset "social update" begin
    market = smallmarket(mix = (lean = 0.0, conformity = 0.0, hold = 1000.0, pricesensitive = 0.0))   # every rule is all Hold
    market.news = 0.0
    orders = fill(0, 1024)
    SocialGraphMarkets._updatesocial!(market, orders, nothing)
    @test all(==(0), market.colors) && all(==(0), orders)                 # all Hold, no news: nothing moves
    panic = falses(1024); panic[1:10] .= true
    SocialGraphMarkets._updatesocial!(market, orders, panic)
    @test all(==(-2), market.colors[1:10]) && all(==(-1), orders[1:10])   # the panic group is at the Sell end
    market = smallmarket(mix = (lean = 1000.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0))   # every rule is all Buy
    market.news = 0.0
    seen = Int64[]
    for t in 1:6
        orders = fill(0, 1024)
        SocialGraphMarkets._updatesocial!(market, orders, nothing)
        market.lastorders = orders
        push!(seen, market.colors[1])
    end
    @test seen == [1, 2, 0, 1, 2, 0]                                      # two steps up, show Buy, return to color 0
end

@testset "social update, three traders by hand" begin
    # trader 1 follows traders 2 and 3, trader 2 follows traders 1 and 3, and trader 3 follows no one.
    # Every attention weight is 1.0, so every trader looks at every trader it follows -
    graph = MySocialGraphModel()
    graph.kind = RandomSocialGraph()
    graph.followed = [[2, 3], [1, 3], Int64[]]
    graph.attention = [[1.0, 1.0], [1.0, 1.0], Float64[]]
    dealer = build(MyDealerModel, (price = 100.0, depth = 5.0, number_of_traders = 3, limit_per_trader = 10 / 225))
    mix = build(MyEntryMixModel, (colors = 5, bins = 9, maxstep = 1, lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0))
    market = build(MySocialMarketModel, (graph = graph, dealer = dealer, entrymix = mix, colors = 5, bins = 9, maxstep = 1, news = 0.0, patience = 5,
        activity = 0.1, windows = (10.0, 40.0), bands = (1.0, 2.0), cash = 1000.0, holdings = 10, exitrule = NoExit(),
        rounding = RoundHalfTowardZero(), reading = ReadIntentions(), fill = FillAtAnyPrice(), seed = 1))

    # five colors, so K = 2 and column s + 2 of market.rules holds middle color s. Entry j of a signal list is bin j - 5 -
    market.rules[1, 2] = rulenumber([-1, -1, -1, -1, -1, -1, 1, -1, -1], 1)   # trader 1, color 0: Buy at bin 2, Sell elsewhere
    market.rules[2, 1] = rulenumber([1, 1, -1, 1, 1, 1, 1, 1, 1], 1)          # trader 2, color -1: Sell at bin -2, Buy elsewhere
    market.rules[3, :] .= rulenumber([1, 1, 1, 1, 0, 1, 1, 1, 1], 1)          # trader 3: Hold at bin 0, Buy elsewhere
    market.colors = [0, -1, 0]
    market.lastorders = [-1, 1, 0]                                          # last step: trader 1 Sell, trader 2 Buy, trader 3 Hold

    orders = fill(0, 3)
    SocialGraphMarkets._updatesocial!(market, orders, nothing)
    @test market.colors[1] == 1 && orders[1] == 0     # total 1 + 0 = 1 over two: bin 4 ⋅ 1 / 2 = 2, Buy, color 1, Hold intention
    @test market.colors[2] == -2 && orders[2] == -1   # total -1 + 0 = -1 over two: bin -2, Sell, color -2, the Sell end

    # trader 3 follows no one, so its bin is 0 in every step, and its rule holds at bin 0 -
    for t in 1:50
        market.lastorders = orders
        orders = fill(0, 3)
        SocialGraphMarkets._updatesocial!(market, orders, nothing)
        @test market.colors[3] == 0 && orders[3] == 0
    end
end

# the three traders of the test set "social update, three traders by hand", with five bins and the largest step 2, and
# with rule 2930, [-2, -1, 0, 1, 2], in every base rule, so that the signal equals the bin -
function threetraderswithstep2()
    graph = MySocialGraphModel()
    graph.kind = RandomSocialGraph()
    graph.followed = [[2, 3], [1, 3], Int64[]]
    graph.attention = [[1.0, 1.0], [1.0, 1.0], Float64[]]
    dealer = build(MyDealerModel, (price = 100.0, depth = 5.0, number_of_traders = 3, limit_per_trader = 10 / 225))
    mix = build(MyEntryMixModel, (colors = 5, bins = 5, maxstep = 2, lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0))
    market = build(MySocialMarketModel, (graph = graph, dealer = dealer, entrymix = mix, colors = 5, bins = 5, maxstep = 2, news = 0.0, patience = 5,
        activity = 0.1, windows = (10.0, 40.0), bands = (1.0, 2.0), cash = 1000.0, holdings = 10, exitrule = NoExit(),
        rounding = RoundHalfTowardZero(), reading = ReadIntentions(), fill = FillAtAnyPrice(), seed = 1))
    market.rules .= 2930
    return market
end

@testset "social update with the largest step 2, three traders by hand" begin
    market = threetraderswithstep2()

    market.colors = [0, 1, -1]; market.lastorders = [1, 1, 1]
    orders = fill(0, 3)
    SocialGraphMarkets._updatesocial!(market, orders, nothing)
    # seats 1 and 2 read two Buy intentions: bin 2, signal 2. Seat 3 follows no one: bin 0, signal 0.
    @test market.colors == [2, 2, -1] && orders == [1, 1, 0]      # seat 1 jumps to the Buy end, seat 2 stops at it

    # the same start in a whole step: the two players who reach the Buy end place Buy orders in that step -
    stepped = threetraderswithstep2()
    stepped.colors = [0, 1, -1]; stepped.lastorders = [1, 1, 1]
    result = step!(stepped, 1)
    @test stepped.colors == [2, 2, -1] && stepped.lastorders == [1, 1, 0]
    @test result.buys == 2 && result.sells == 0 && result.rejected == 0

    market.colors = [-1, 0, 0]; market.lastorders = [-1, -1, 0]
    orders = fill(0, 3)
    SocialGraphMarkets._updatesocial!(market, orders, nothing)
    # seats 1 and 2 each read one Sell and one Hold intention: bin -1, signal -1.
    @test market.colors == [-2, -1, 0] && orders == [-1, 0, 0]

    market.colors = [-1, 0, 0]; market.lastorders = [-1, -1, -1]
    orders = fill(0, 3)
    SocialGraphMarkets._updatesocial!(market, orders, nothing)
    # seats 1 and 2 read two Sell intentions: bin -2, signal -2. Seat 1 stops at the Sell end.
    @test market.colors == [-2, -2, 0] && orders == [-1, -1, 0]
end

@testset "price-sensitive update" begin
    market = smallmarket(mix = (lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 1.0))   # every seat is price-sensitive
    market.activity = 1.0                                   # every price-sensitive trader acts
    market.pricesensitive[4] = false                        # seat 4 is social
    market.average[1:3] .= [110.0, 90.0, 100.0]
    market.spread[1:3] .= [2.0, 2.0, 1.0]
    market.window[1:3] .= 10.0
    market.band[1:3] .= 1.0
    orders = fill(7, 1024)                                  # 7 marks an entry that no update has written
    SocialGraphMarkets._updatepricesensitive!(market, orders, nothing)
    # the price is 100: μ moves a tenth of the way to the price, then σ a tenth of the way to |price - μ| -
    @test market.average[1:3] ≈ [109.0, 91.0, 100.0]
    @test market.spread[1:3] ≈ [2.7, 2.7, 0.9]
    @test orders[1:3] == [1, -1, 0]                         # below 109 - 2.7: Buy; above 91 + 2.7: Sell; inside the band: Hold
    @test orders[4] == 7                                    # a social seat is left alone
    market.activity = 0.0                                   # no price-sensitive trader acts
    panic = falses(1024); panic[3] = true
    SocialGraphMarkets._updatepricesensitive!(market, orders, panic)
    @test orders[1:3] == [0, 0, -1]                         # Hold without acting; the panicking trader sells
end

@testset "random draws" begin
    market = smallmarket()                                  # about 9% of the seats are price-sensitive
    links = sum(length, market.graph.followed)
    attention = copy(market.attentionrng)
    news = copy(market.newsrng)
    price = copy(market.pricerng)

    # the social update: one attention draw per link and one news draw per seat; price-sensitive seats are left alone -
    orders = fill(7, 1024)
    SocialGraphMarkets._updatesocial!(market, orders, nothing)
    @test all(==(7), orders[market.pricesensitive]) && all(in((-1, 0, 1)), orders[.!market.pricesensitive])
    @test all(==(0), market.colors[market.pricesensitive])
    for k in 1:links
        rand(attention)
    end
    for k in 1:1024
        rand(news)
    end
    @test rand(attention) == rand(market.attentionrng) && rand(news) == rand(market.newsrng)

    # the price-sensitive update: one activity draw per seat; social seats are left alone -
    orders = fill(7, 1024)
    SocialGraphMarkets._updatepricesensitive!(market, orders, nothing)
    @test all(==(7), orders[.!market.pricesensitive]) && all(in((-1, 0, 1)), orders[market.pricesensitive])
    for k in 1:1024
        rand(price)
    end
    @test rand(price) == rand(market.pricerng)
end

@testset "news" begin
    market = smallmarket(mix = (lean = 0.0, conformity = 0.0, hold = 1000.0, pricesensitive = 0.0))   # every rule is all Hold
    market.news = 1.0
    SocialGraphMarkets._updatesocial!(market, fill(0, 1024), nothing)
    @test all(c -> c == -1 || c == 1, market.colors)                      # every player at color 0 moves one color
    @test 0.45 < count(==(1), market.colors) / 1024 < 0.55               # about half up and half down
    market.news = 0.0
    colors = copy(market.colors)
    for t in 1:20
        SocialGraphMarkets._updatesocial!(market, fill(0, 1024), nothing)
    end
    @test market.colors == colors                                         # no news and all Hold: no color changes
end
