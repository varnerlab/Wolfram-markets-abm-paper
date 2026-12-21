@testset "ladder moves after filled dealer orders" begin
    market = smallmarket(N=64, colors=5, news=0.0, fill=LimitPriceFill(0.02),
        mix=(lean=0.0, conformity=0.0, hold=0.0, pricesensitive=0.0), limit_per_trader=1.0)
    market.rules .= rulenumber(zeros(Int, 9), 1)
    for (i, side) in enumerate((1, -1, 1, -1))
        market.colors[i] = side
        market.rules[i, side+2] = rulenumber(fill(side, 9), 1)
    end
    first = step!(market, 1)
    @test first.filled == 4 && first.matched == 0 && first.dealer == 0
    @test market.lastcolors[1:4] == [2, -2, 2, -2]
    ordinary = deepcopy(market)
    @test step!(ordinary, 2).filled == 0 && all(iszero, ordinary.colors)

    switching = deepcopy(market)
    opposite = zeros(Int, 64)
    opposite[1:4] .= -2
    switched = step!(switching, 2; endreset=opposite)
    @test switching.lastcolors[1:4] == [-2, 2, -2, 2]
    @test switched.filled == 4 && switched.matched == 0 && switched.dealer == 0
    @test switching.holdings[1:4] == fill(10, 4)

    reset = zeros(Int, 64)
    reset[1:4] = [1, 1, 2, 2]
    second = step!(market, 2; endreset=reset)
    @test market.lastcolors[1:4] == [1, -1, 2, -2]
    @test second.buys == second.sells == 1 && second.filled == 2 && second.matched == 0
    @test market.holdings[1:4] == [11, 9, 12, 8]
    @test_throws ArgumentError step!(market, 3; endreset=[1])
    @test_throws ArgumentError step!(market, 3; endreset=fill(3, 64))
    @test_throws ArgumentError step!(market, 3; endreset=fill(-3, 64))

    # A waiting buyer keeps exactly one buy order even if the reset would switch sides.
    market.waiting[3] = true
    push!(market.buyqueue, MyOrderModel(3, 1, 2, 0.01))
    opposite .= 0
    opposite[3] = -2
    step!(market, 3; endreset=opposite)
    @test market.waiting[3] && market.colors[3] == 2
    @test count(order -> order.trader == 3, market.buyqueue.items) == 1
end

@testset "opposite readings of a headline move traders on the ladder" begin
    market = smallmarket(N=64, colors=5, news=0.0, fill=LimitPriceFill(0.05),
        mix=(lean=0.0, conformity=0.0, hold=0.0, pricesensitive=0.0), limit_per_trader=1.0)
    market.rules .= rulenumber(zeros(Int, 9), 1)
    moves = zeros(Int8, 64)
    @test_throws ArgumentError step!(market, 1; headline_moves=Int8[1])
    @test_throws ArgumentError step!(market, 1; headline_moves=fill(Int8(-2), 64))
    @test market.steps == 0
    moves[1:2] = [1, -1]
    @test step!(market, 1; headline_moves=moves).filled == 0
    @test market.lastcolors[1:2] == [1, -1] && all(iszero, market.lastcolors[3:end])
    second = step!(market, 2; headline_moves=moves)
    @test second.buys == second.sells == 1 && second.filled == 2 && second.matched == 0
    reset = zeros(Int, 64)
    reset[1:2] = [2, -2]
    moves[1:2] .= -1
    step!(market, 3; headline_moves=moves, endreset=reset)
    @test market.lastcolors[1:2] == [2, 2]
    market.waiting[1] = true
    push!(market.buyqueue, MyOrderModel(1, 1, 3, 0.01))
    step!(market, 4; headline_moves=moves)
    @test market.waiting[1] && market.colors[1] == 2
    @test count(order -> order.trader == 1, market.buyqueue.items) == 1
end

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

@testset "re-seating in an open market" begin
    for exitrule in (ExitWhenEmpty(), RandomTurnover(0.01))
        market = smallmarket(exitrule = exitrule)
        shares = sum(market.holdings) + market.dealer.shares
        cash = sum(market.cash) + market.dealer.cash
        log = SocialGraphMarkets._leaverlog()
        entries = 0
        stale = 0                                                         # orders placed before the current player of the seat entered
        badnew = 0                                                        # new players without Hold, color 0, and the starting budget
        for t in 1:1000
            entries += step!(market, t; leaverlog = log).left
            for queue in (market.buyqueue, market.sellqueue), order in queue.items
                if order.step <= market.born[order.trader]
                    stale += 1
                end
            end
            for i in 1:1024
                if market.born[i] == t && (market.lastorders[i] != 0 || market.colors[i] != 0 || market.cash[i] != 1000.0 || market.holdings[i] != 10)
                    badnew += 1
                end
            end
        end
        @test entries > 0 && length(log.seat) == entries
        @test stale == 0 && badnew == 0
        @test sum(market.holdings) + market.dealer.shares == shares + 10 * entries - sum(log.holdings)
        @test sum(market.cash) + market.dealer.cash ≈ cash + 1000.0 * entries - sum(log.cash) rtol = 1e-10
    end
end

@testset "the orders of a player who leaves are canceled" begin
    market = smallmarket(exitrule = ExitWhenEmpty(), mix = (lean = 0.0, conformity = 0.0, hold = 1000.0, pricesensitive = 0.0))   # every rule is all Hold
    market.news = 0.0                                                     # no player forms a Buy or Sell intention
    for i in 101:200
        push!(market.buyqueue, MyOrderModel(i, 1, 0, Inf))                     # more Buy orders than the dealer fills in one step
    end
    for k in 1:3
        push!(market.buyqueue, MyOrderModel(5, 1, 0, Inf))                     # three Buy orders of the player in seat 5, at the back
    end
    market.holdings[5] = 0                                                # the player in seat 5 owns no share and leaves after step 1
    result = step!(market, 1)
    @test result.left == 1 && result.filled == market.dealer.limit && result.canceled == 3
    @test all(order -> order.trader != 5, market.buyqueue.items) && length(market.buyqueue) == 100 - market.dealer.limit
    @test market.born[5] == 1 && market.holdings[5] == 10 && market.cash[5] == 1000.0
end

@testset "3 and 7 colors conserve shares and cash" begin
    for colors in (3, 7)
        closed = smallmarket(colors = colors)
        shares = sum(closed.holdings) + closed.dealer.shares
        cash = sum(closed.cash) + closed.dealer.cash
        run = simulate(closed, 300)
        @test size(run.colorcounts, 2) == colors && sum(run.record.left) == 0
        @test any(>(0), run.colorcounts[:, 1]) && any(>(0), run.colorcounts[:, end])   # players reach both ends of the ladder
        @test sum(closed.holdings) + closed.dealer.shares == shares
        @test sum(closed.cash) + closed.dealer.cash ≈ cash rtol = 1e-10
        for exitrule in (ExitWhenEmpty(), RandomTurnover(0.01))
            open = smallmarket(colors = colors, exitrule = exitrule)
            shares = sum(open.holdings) + open.dealer.shares
            cash = sum(open.cash) + open.dealer.cash
            run = simulate(open, 300)
            entries = sum(run.record.left)
            @test entries > 0 && size(run.leavers, 1) == entries
            @test sum(open.holdings) + open.dealer.shares == shares + 10 * entries - sum(run.leavers.holdings)
            @test sum(open.cash) + open.dealer.cash ≈ cash + 1000.0 * entries - sum(run.leavers.cash) rtol = 1e-10
        end
    end
end

@testset "reassigned signal bins and submitted seats" begin
    market = smallmarket(N=16, kind=GridSocialGraph(), bins=5, fill=LimitPriceFill(0.002),
        mix=(lean=0.0, conformity=0.0, hold=0.0, pricesensitive=0.0), news=0.0)
    # This rule moves up on a positive bin and down on a negative bin.
    market.rules .= rulenumber([-1,-1,0,1,1],1)
    submitted = [-1]
    @test_throws ArgumentError step!(market,1; observedbins=[2], submitted=submitted)
    @test_throws ArgumentError step!(market,1; observedbins=fill(3,16), submitted=submitted)
    @test submitted==[-1] && market.steps==0
    bins = repeat([-2,2],8)
    step!(market,1;observedbins=bins,submitted=submitted)
    @test market.colors==sign.(bins) && isempty(submitted)
    placed = step!(market,2;observedbins=bins,submitted=submitted)
    @test sort(submitted)==collect(1:16)
    @test placed.buys==placed.sells==8
end
