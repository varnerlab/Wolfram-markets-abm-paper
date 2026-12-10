@testset "binshares" begin
    allsocial = (lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0)
    market = smallmarket(; N = 16, kind = GridSocialGraph(), mix = allsocial)

    # every trader shows Hold: every social player reads bin 0
    market.lastorders .= 0
    @test binshares(market) == [0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0]

    # seat 6 shows Sell: its 4 followers read bin -1
    market.lastorders[6] = -1
    @test binshares(market)[4] == 4 / 16
    @test binshares(market)[5] == 12 / 16

    # a price-sensitive follower of seat 6 is not counted
    followers = [i for i in 1:16 if 6 in market.graph.followed[i]]
    market.pricesensitive[followers[1]] = true
    @test binshares(market)[4] == 3 / 15
    @test sum(binshares(market)) ≈ 1.0

    # every trader shows Buy: every social player reads bin 4
    market.lastorders .= 1
    @test binshares(market)[9] == 1.0

    # no social player
    market.pricesensitive .= true
    @test binshares(market) == zeros(9)

    # the function changes nothing and draws nothing
    market = smallmarket(; N = 16, kind = GridSocialGraph(), mix = allsocial)
    orders = copy(market.lastorders)
    stream = copy(market.attentionrng)
    binshares(market)
    @test market.lastorders == orders
    @test market.attentionrng == stream

    # the bin uses the rounding of the market: seat 1 follows 8 traders, 3 of them show Sell, value -1.5
    towardzero = smallmarket(; N = 16, kind = GridSocialGraph(), mix = allsocial, rounding = RoundHalfTowardZero())
    halfdown = smallmarket(; N = 16, kind = GridSocialGraph(), mix = allsocial, rounding = RoundHalfDown())
    for m in (towardzero, halfdown)
        m.graph.followed[1] = collect(2:9)
        m.lastorders .= 0
        m.lastorders[2:4] .= -1
    end
    @test binshares(towardzero)[4] - binshares(halfdown)[4] == 1 / 16   # bin -1 under RoundHalfTowardZero
    @test binshares(halfdown)[3] - binshares(towardzero)[3] == 1 / 16   # bin -2 under RoundHalfDown

    # a seat that follows no one counts at bin 0: every trader shows Sell, and seat 1 follows no one
    alone = smallmarket(; N = 16, kind = GridSocialGraph(), mix = allsocial)
    alone.graph.followed[1] = Int64[]
    alone.lastorders .= -1
    @test binshares(alone)[5] == 1 / 16
    @test binshares(alone)[1] == 15 / 16
end
