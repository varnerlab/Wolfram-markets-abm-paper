# copies of the five random streams of a market other than the entry stream: attention, news, activity, order, and turnover -
streams(m) = (attention = copy(m.attentionrng), news = copy(m.newsrng), price = copy(m.pricerng), order = copy(m.orderrng),
    turnover = copy(m.turnoverrng))

# the draws of the player in seat i: price-sensitive or not, the base rules, the window, and the band width -
newplayer(m, i) = (m.pricesensitive[i], m.rules[i, :], m.window[i], m.band[i])

@testset "an entry depends only on the entry seed, the seat, and the step" begin
    m1 = smallmarket(exitrule = ExitWhenEmpty())
    m2 = smallmarket(exitrule = ExitWhenEmpty())
    simulate(m1, 50)                                                   # m1 has a history of entries, m2 has none
    @test sum(m1.born .> 0) > 0 && m1.entryseed == m2.entryseed && m1.entryseed != smallmarket(seed = 2).entryseed
    for (i, t) in ((7, 120), (500, 51), (1024, 3000))
        SocialGraphMarkets._enter!(m1, i, t)
        SocialGraphMarkets._enter!(m2, i, t)
        @test newplayer(m1, i) == newplayer(m2, i)
    end
    SocialGraphMarkets._enter!(m1, 8, 120)                             # another seat at the same step
    SocialGraphMarkets._enter!(m2, 7, 121)                             # the same seat at another step
    @test newplayer(m1, 8) != newplayer(m1, 7) && newplayer(m2, 7) != newplayer(m1, 7)
end

@testset "an entry takes a fixed number of draws from its own stream only" begin
    market = smallmarket()
    before = streams(market)
    for q in (0.0, 1.0)                                                # a social player, then a price-sensitive player
        setentrymix!(market, build(MyEntryMixModel, (colors = 5, bins = 9, maxstep = 1, lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = q)))
        SocialGraphMarkets._enter!(market, 9, 77)
        @test market.pricesensitive[9] == (q == 1.0)
        reference = Xoshiro((UInt128(market.entryseed) << 64) + (UInt128(9) << 32) + UInt128(77))
        for k in 1:(1 + 9 * 3 + 2)                                     # one draw, nine per base rule, the window, the band
            rand(reference)
        end
        @test market.entryrng == reference
    end
    @test streams(market) == before                                    # the other five streams are untouched
    @test_throws ArgumentError SocialGraphMarkets._enter!(market, 9, -1)
end

@testset "an entry with the largest step 2 takes 1 + bins ⋅ (colors - 2) + 2 draws from its own stream only" begin
    market = smallmarket(bins = 5, maxstep = 2)                        # five colors, five bins, and five signals at each bin
    before = streams(market)
    for q in (0.0, 1.0)                                                # a social player, then a price-sensitive player
        setentrymix!(market, build(MyEntryMixModel, (colors = 5, bins = 5, maxstep = 2, lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = q)))
        SocialGraphMarkets._enter!(market, 9, 77)
        @test market.pricesensitive[9] == (q == 1.0)
        reference = Xoshiro((UInt128(market.entryseed) << 64) + (UInt128(9) << 32) + UInt128(77))
        for k in 1:(1 + 5 * 3 + 2)                                     # one draw, five per base rule, the window, the band
            rand(reference)
        end
        @test market.entryrng == reference
    end
    @test streams(market) == before                                    # the other five streams are untouched
end

@testset "random turnover draws from its own stream" begin
    a = smallmarket(exitrule = RandomTurnover(0.01))
    b = smallmarket(exitrule = RandomTurnover(0.01), mix = (lean = -0.5, conformity = 2.0, hold = 0.3, pricesensitive = 0.5))
    c = smallmarket(exitrule = RandomTurnover(0.01), colors = 7)
    ra = simulate(a, 300)
    rb = simulate(b, 300)
    rc = simulate(c, 300)
    @test size(ra.leavers, 1) > 0
    @test ra.leavers.seat == rb.leavers.seat && ra.leavers.step == rb.leavers.step   # the same seats leave at the same steps
    @test ra.leavers.seat == rc.leavers.seat && ra.leavers.step == rc.leavers.step
    @test streams(a) == streams(b) && streams(a) == streams(c)
    @test ra.record.price != rb.record.price                           # the two runs differ
end

@testset "a seat that changes players at the same step in two runs gets the same new player" begin
    quietmarket = smallmarket(exitrule = ExitWhenEmpty())
    panicmarket = smallmarket(exitrule = ExitWhenEmpty())
    group = mostfollowed(quietmarket.graph, 10)
    quiet = simulate(quietmarket, 400; snapshots = [400])
    panic = simulate(panicmarket, 400; panicgroup = group, panicsteps = 201:250, snapshots = [400])
    @test streams(quietmarket) == streams(panicmarket)
    @test quiet.leavers.seat != panic.leavers.seat                     # different seats leave in the two runs
    q = quiet.snapshots[1]
    p = panic.snapshots[1]
    same = [i for i in 1:1024 if q.age[i] == p.age[i] && 400 - q.age[i] > 200]   # entered at the same step after the panic began
    @test length(same) > 0
    @test all(i -> q.rules[i, :] == p.rules[i, :] && q.pricesensitive[i] == p.pricesensitive[i], same)
end

@testset "a run and its control keep equal streams after they diverge" begin
    for kind in (GridSocialGraph(), RandomSocialGraph(), PreferentialSocialGraph(), SmallWorldSocialGraph())
        quietmarket = smallmarket(kind = kind)
        panicmarket = smallmarket(kind = kind)
        group = mostfollowed(quietmarket.graph, 10; seed = 1)
        quiet = simulate(quietmarket, 400)
        panic = simulate(panicmarket, 400; panicgroup = group, panicsteps = 201:250)
        @test quiet.record.price[end] != panic.record.price[end]            # the two runs diverge
        @test streams(quietmarket) == streams(panicmarket)                  # and still share the random numbers
    end
end
