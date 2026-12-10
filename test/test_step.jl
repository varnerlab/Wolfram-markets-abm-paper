@testset "closed market" begin
    market = smallmarket()
    shares = sum(market.holdings) + market.dealer.shares
    cash = sum(market.cash) + market.dealer.cash
    for t in 1:300
        result = step!(market, t)
        @test result.left == 0
    end
    @test all(==(0), market.born)
    @test sum(market.holdings) + market.dealer.shares == shares
    @test sum(market.cash) + market.dealer.cash ≈ cash rtol = 1e-10
end

@testset "leave when empty" begin
    market = smallmarket(exitrule = ExitWhenEmpty(), mix = (lean = 0.5, conformity = 0.0, hold = 0.0, pricesensitive = 0.0))
    log = SocialGraphMarkets._leaverlog()                                 # ten empty typed columns
    left = 0
    highest = 0.0
    for t in 1:1500
        left += step!(market, t; leaverlog = log).left
        price = dealerprice(market.dealer)
        highest = max(highest, price)
        for i in 1:1024
            if market.born[i] < t                                         # every player who did not just enter can trade both ways
                @test market.holdings[i] >= 1 && market.cash[i] >= price
            end
        end
    end
    @test left > 0 && all(column -> length(column) == left, log)
    @test log.step isa Vector{Int64} && log.pricesensitive isa Vector{Bool} && log.cash isa Vector{Float64}
    @test all(>=(1), log.age)
    @test all((log.holdings .< 1) .| (log.cash .< highest))             # every leaver was out of shares or short of cash
end

@testset "a new player who cannot pay stays one step" begin
    market = smallmarket(exitrule = ExitWhenEmpty(), mix = (lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0))
    market.news = 0.0                                                     # with no news, no trader reaches an end of the ladder in its first step
    market.dealer.cash = 5000.0 * market.dealer.shares                    # a price of 5,000, above the starting cash of 1,000
    first = step!(market, 1)
    @test first.left == 1024                                              # no trader trades in step 1, and none can pay: all leave
    @test all(==(1), market.born)
    second = step!(market, 2)
    @test second.left == 1024                                             # the players who entered at step 1 stayed for step 2
    @test all(==(2), market.born)
end

@testset "random turnover" begin
    market = smallmarket(exitrule = RandomTurnover(0.01))
    left = sum(step!(market, t).left for t in 1:200)
    @test 0.007 < left / (200 * 1024) < 0.013
end

@testset "the color count of a step" begin
    market = smallmarket()
    control = smallmarket()
    K = div(market.number_of_colors - 1, 2)
    colorcount = zeros(Int64, market.number_of_colors)
    for t in 1:50
        result = step!(market, t; colorcount = colorcount)
        @test result == step!(control, t)                                 # the buffer does not change the step
        social = findall(.!market.pricesensitive)
        @test sum(colorcount) == length(social)
        @test colorcount == [count(==(s), market.colors[social]) for s in -K:K]
    end
end

@testset "a wrong color buffer stops the step before it changes the market" begin
    market = smallmarket()
    control = smallmarket()
    @test_throws ArgumentError step!(market, 1; colorcount = zeros(Int64, 3))
    @test market.attentionrng == control.attentionrng && market.newsrng == control.newsrng && market.orderrng == control.orderrng
    @test market.colors == control.colors && market.lastorders == control.lastorders && market.steps == 0
end
