# 64 social seats that never move by themselves: no news, and every rule holds at every bin -
function quiet(fill; patience = 5)
    market = smallmarket(N = 64, kind = GridSocialGraph(), bins = 5, reading = ReadColors(), rounding = RoundHalfAwayFromZero(),
        news = 0.0, fill = fill, mix = (lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0))
    market.rules .= 121                                   # Hold at each of the 5 bins
    market.patience = patience
    return market
end
sellsnext!(market, i) = (market.rules[i, :] .= 0; market.colors[i] = -1)   # rule 0 sells at every bin: seat i reaches -2 in the next step

@testset "dealer fills in submission order across sides by default" begin
    for seed in 1:8
        market = quiet(LimitPriceFill(0.05))
        market.orderrng = Xoshiro(seed)
        market.dealer.limit = 1
        for i in (1,3)
            sellsnext!(market, i)
        end
        for i in (2,4)
            market.rules[i,:] .= 242
            market.colors[i] = 1
        end
        submitted = Int[]
        first = step!(market, 1; submitted=submitted)
        @test first.matched == 0 && first.filled == 1
        @test !market.waiting[submitted[1]]
        @test all(market.waiting[submitted[2:end]])
        sellsnext!(market, 5)
        second = step!(market, 2)
        @test second.matched == 0 && second.filled == 1
        @test !market.waiting[submitted[2]] && market.waiting[5]
    end
    @test_throws ArgumentError step!(quiet(FillAtAnyPrice()), 1; arrivalrank=zeros(Int,64))

    # Multiple waiting orders from the same trader retain their own submission positions.
    market = quiet(FillAtAnyPrice())
    market.dealer.limit = 1
    sides = zeros(Int, 64)
    sides[1:2] = [1, -1]
    expected = Tuple{Int, Int}[]
    for t in 1:2
        submitted = Int[]
        SocialGraphMarkets._placeorders!(market, sides, t, submitted)
        append!(expected, [(i, sides[i]) for i in submitted])
        sides .*= -1
    end
    for (trader, side) in expected
        shares = market.holdings[trader]
        fill = SocialGraphMarkets._dealerfill!(market)
        @test fill.filled == 1 && fill.net == side
        @test market.holdings[trader] == shares + side
    end
end

@testset "limit prices" begin
    market = quiet(LimitPriceFill(0.01))
    orders = zeros(Int64, 64)
    orders[1] = 1
    orders[2] = -1
    first = SocialGraphMarkets._placeorders!(market, orders, 1)
    @test first.buys == 1 && first.sells == 1
    @test peek(market.buyqueue).limit ≈ 101.0
    @test peek(market.sellqueue).limit ≈ 99.0
    @test market.waiting[1] && market.waiting[2]
    second = SocialGraphMarkets._placeorders!(market, orders, 2)   # both players wait: no new order, and no rejection
    @test second.buys == 0 && second.sells == 0 && second.rejected == 0
    @test length(market.buyqueue) == 1 && length(market.sellqueue) == 1
end

@testset "a Sell order outside its limit waits" begin
    market = quiet(LimitPriceFill(0.0))
    sellsnext!(market, 2)
    for t in 1:3
        result = step!(market, t)
        @test market.colors[2] == -2 && market.lastcolors[2] == -2 && market.lastorders[2] == -1
        @test length(market.sellqueue) == 1 && market.waiting[2]
        @test market.holdings[2] == 10
        @test dealerprice(market.dealer) == 100.0
        if t == 1
            @test result.sells == 1
        else
            @test result.sells == 0                                     # the waiting player places no second order
        end
    end
end

@testset "canceled after patience steps" begin
    market = quiet(LimitPriceFill(0.0))                                 # patience is 5 steps
    sellsnext!(market, 2)
    for t in 1:7
        result = step!(market, t)
        if t == 6
            @test market.waiting[2] == false && length(market.sellqueue) == 0
            @test result.canceled == 1
        end
        if t == 7
            @test market.colors[2] == 0
        end
    end
end

@testset "filled, then back to 0" begin
    market = quiet(LimitPriceFill(0.01))
    sellsnext!(market, 2)
    step!(market, 1)
    @test market.holdings[2] == 9 && market.waiting[2] == false && market.colors[2] == -2
    step!(market, 2)
    @test market.colors[2] == 0
end

@testset "fills when the price comes back" begin
    market = quiet(LimitPriceFill(0.0); patience = 50)
    sellsnext!(market, 2)
    step!(market, 1)                                                    # the Sell order of seat 2 waits at the limit price 100
    market.dealer.cash = 101.0 * market.dealer.shares                   # the dealer's price is now 101
    step!(market, 2)
    @test market.holdings[2] == 9 && market.waiting[2] == false
    step!(market, 3)
    @test market.colors[2] == 0
end

@testset "cannot back the order" begin
    market = quiet(LimitPriceFill(0.01))
    sellsnext!(market, 2)
    market.holdings[2] = 0
    result = step!(market, 1)
    @test result.sells == 0 && result.rejected == 1
    @test market.waiting[2] == false && market.colors[2] == -2
    step!(market, 2)
    @test market.colors[2] == 0
end

@testset "an order passed over keeps its place" begin
    market = quiet(LimitPriceFill(0.01))                                # the dealer's price is 100
    push!(market.sellqueue, MyOrderModel(2, -1, 1, 101.0))              # sells only at 101 or more
    push!(market.sellqueue, MyOrderModel(3, -1, 1, 99.0))
    push!(market.buyqueue, MyOrderModel(4, 1, 1, 101.0))
    market.waiting[2:4] .= true
    result = SocialGraphMarkets._dealerfill!(market)
    @test result == (net = 0, filled = 2, rejected = 0)
    @test market.holdings[3] == 9 && market.holdings[4] == 11 && market.holdings[2] == 10
    @test length(market.sellqueue) == 1 && peek(market.sellqueue).trader == 2
    @test findall(market.waiting) == [2]
end

@testset "tolerance 0: the dealer fills nothing" begin
    market = smallmarket(N = 256, bins = 5, reading = ReadColors(), fill = LimitPriceFill(0.0))
    record = simulate(market, 100).record
    @test all(record.filled .== 0)
    @test all(record.price .== 100.0)
end

@testset "chance 1 is the limit price with tolerance Inf" begin
    chance = smallmarket(N = 256, seed = 7, bins = 5, reading = ReadColors(), fill = ChanceFill(1.0))
    limit = smallmarket(N = 256, seed = 7, bins = 5, reading = ReadColors(), fill = LimitPriceFill(Inf))
    first = simulate(chance, 200)
    second = simulate(limit, 200)
    @test isequal(first.record, second.record)
    @test chance.colors == limit.colors
end

@testset "chance 0: nothing fills" begin
    market = smallmarket(N = 256, bins = 5, reading = ReadColors(), fill = ChanceFill(0.0))
    record = simulate(market, 60).record
    @test sum(record.matched) == 0 && sum(record.filled) == 0
    @test sum(record.canceled) > 0

    # no player leaves and no order can trade, so no order is rejected after it is placed: every order placed is
    # canceled or still waits at the end of the run -
    @test sum(record.left) == 0
    @test sum(record.canceled) + record.buyqueue[end] + record.sellqueue[end] == sum(record.buys) + sum(record.sells)
end

@testset "news does not move a player whose order waits" begin
    # under the chance 0 no order fills, so the Sell orders of seats 2, 4, 6, and 8 and the Buy orders of seats 3, 5,
    # 7, and 9 wait after step 1 -
    market = quiet(ChanceFill(0.0))
    for i in (2, 4, 6, 8)
        sellsnext!(market, i)
    end
    for i in (3, 5, 7, 9)
        market.rules[i, :] .= 242                                       # rule 242 buys at every bin
        market.colors[i] = 1
    end
    step!(market, 1)
    @test findall(market.waiting) == collect(2:9)

    # with the news chance 1.0, the news moves every player whose order does not wait, and no player whose order waits -
    market.news = 1.0
    other = copy(market.newsrng)                                        # a copy of the news stream, which takes the same draws
    orders = zeros(Int64, 64)
    SocialGraphMarkets._updatesocial!(market, orders, nothing)
    @test market.colors[[2, 4, 6, 8]] == fill(-2, 4) && orders[[2, 4, 6, 8]] == fill(-1, 4)
    @test market.colors[[3, 5, 7, 9]] == fill(2, 4) && orders[[3, 5, 7, 9]] == fill(1, 4)
    @test all(abs.(market.colors[vcat(1, 10:64)]) .== 1)                # every other seat holds at color 0, and the news moves it
    for k in 1:64                                                       # one news draw for each seat, whether or not its order waits
        rand(other)
    end
    @test rand(market.newsrng) == rand(other)
end

@testset "one draw for each order" begin
    for (rule, draws) in ((ChanceFill(0.5), 5), (LimitPriceFill(0.01), 0))
        market = quiet(rule)
        for i in 1:3
            push!(market.buyqueue, MyOrderModel(i, 1, 1, Inf))
        end
        for i in 4:5
            push!(market.sellqueue, MyOrderModel(i, -1, 1, -Inf))
        end
        other = copy(market.fillrng)
        SocialGraphMarkets._drawfills!(market)
        for k in 1:draws
            rand(other)
        end
        @test rand(market.fillrng) == rand(other)
    end
end

@testset "a forced seller loses its Buy order" begin
    market = quiet(LimitPriceFill(0.0))
    market.rules[2, :] .= 242                                           # rule 242 buys at every bin
    market.colors[2] = 1
    step!(market, 1)                                                    # seat 2 at 2, and its Buy order waits
    @test market.colors[2] == 2 && length(market.buyqueue) == 1 && market.waiting[2]
    panic = falses(64)
    panic[2] = true
    result = step!(market, 2; panic = panic)
    @test length(market.buyqueue) == 0 && market.colors[2] == -2
    @test length(market.sellqueue) == 1 && peek(market.sellqueue).trader == 2 && market.waiting[2]
    @test result.canceled == 1 && result.sells == 1
end

@testset "a player and its order stay together" begin
    # the two fill rules that tie a player to its order, each with an exit rule, and a panic group of seats 1 to 100 in
    # steps 101 to 120. Each case runs with five bins, once with the largest step 1 and once with the largest step 2 -
    for (rule, exitrule) in ((LimitPriceFill(0.002), ExitWhenEmpty()), (ChanceFill(0.3), RandomTurnover(0.01))), maxstep in (1, 2)
        market = smallmarket(N = 1024, bins = 5, maxstep = maxstep, reading = ReadColors(), rounding = RoundHalfAwayFromZero(), exitrule = exitrule,
            fill = rule, mix = (lean = 0.0, conformity = 2.0, hold = 0.0, pricesensitive = 20 / 225))
        K = div(market.number_of_colors - 1, 2)                         # the colors run from -K, the Sell end, to K, the Buy end
        panic = falses(1024)
        panic[1:100] .= true
        waited = 0                                                      # the orders that waited at the end of a step, over the run
        panicbuys = 0                                                   # the waiting Buy orders of the panic group at the panic steps of this run
        for t in 1:300
            if (101 <= t <= 120)
                panicbuys += count(order -> panic[order.trader], market.buyqueue.items)
                step!(market, t; panic = panic)
            else
                step!(market, t)
            end
            seats = vcat([order.trader for order in market.buyqueue.items], [order.trader for order in market.sellqueue.items])
            @test allunique(seats)
            @test findall(market.waiting) == sort(seats)
            waited += length(seats)

            # every social player whose order waits is at the end of the ladder on the side of its order: the Buy end K
            # for a Buy order and the Sell end -K for a Sell order -
            buyers = [order.trader for order in market.buyqueue.items if !market.pricesensitive[order.trader]]
            sellers = [order.trader for order in market.sellqueue.items if !market.pricesensitive[order.trader]]
            @test all(==(K), market.colors[buyers]) && all(==(-K), market.colors[sellers])
        end
        @test waited > 0                                                # the run has orders that wait
        if rule isa ChanceFill
            @test panicbuys > 0                                         # the panic cancels waiting Buy orders in some steps of this run
        end
    end
end

@testset "rejected settings" begin
    for rule in (LimitPriceFill(-0.1), LimitPriceFill(NaN), ChanceFill(1.5), ChanceFill(-0.1))
        @test_throws ArgumentError smallmarket(N = 64, fill = rule)
    end
    @test occursin("tolerance", errormessage(() -> smallmarket(N = 64, fill = LimitPriceFill(NaN))))
    @test occursin("chance", errormessage(() -> smallmarket(N = 64, fill = ChanceFill(1.5))))
end

@testset "any price: no order waits, and every order can trade at any price" begin
    market = smallmarket(N = 256, seed = 5, fill = FillAtAnyPrice())
    for t in 1:100
        step!(market, t)
        @test all(market.waiting .== false)
    end
    market = smallmarket(N = 256, seed = 5, fill = FillAtAnyPrice())
    orders = zeros(Int64, 256)
    orders[1] = 1
    orders[2] = -1
    SocialGraphMarkets._placeorders!(market, orders, 1)
    @test peek(market.buyqueue).trader == 1 && peek(market.buyqueue).limit == Inf
    @test peek(market.sellqueue).trader == 2 && peek(market.sellqueue).limit == -Inf
    @test all(market.waiting .== false)
end

@testset "the dealer is the only buyer and seller" begin
    market = quiet(LimitPriceFill(0.01))
    market.dealer.limit = 1
    market.rules[1, :] .= 242
    market.colors[1] = 1
    sellsnext!(market, 2)
    cash = market.dealer.cash
    shares = market.dealer.shares
    buyprice = cash / (shares - 1)
    first = step!(market, 1; buys_first=true) # replay the documented buyer-then-seller example
    @test first.buys == first.sells == first.filled == 1
    @test first.matched == 0 && first.dealer == 1
    @test market.cash[1] ≈ 1000 - buyprice
    @test market.holdings[1:2] == [11, 10] && market.cash[2] == 1000
    @test market.dealer.shares == shares - 1 && market.dealer.cash ≈ cash + buyprice
    @test market.waiting[2] && first.sellqueue == 1
    sellprice = market.dealer.cash / (market.dealer.shares + 1)
    second = step!(market, 2)
    @test second.matched == 0 && second.filled == 1 && second.dealer == -1
    @test market.cash[2] ≈ 1000 + sellprice
    @test market.holdings[2] == 9 && !market.waiting[2]
    @test market.dealer.shares == shares && market.dealer.cash ≈ cash

    # Both price limits accept the posted quote, but neither accepts the dealer's execution price.
    market = quiet(LimitPriceFill(0.0))
    market.rules[1, :] .= 242
    market.colors[1] = 1
    sellsnext!(market, 2)
    first = step!(market, 1)
    @test first.matched == first.filled == 0 && first.buyqueue == first.sellqueue == 1
    @test findall(market.waiting) == [1, 2]

    # At its inventory floor the dealer can accept a trader's sale to replenish its stock.
    market.dealer.cash = 100.0
    market.dealer.shares = 1.0
    buy = only(market.buyqueue.items)
    market.buyqueue.items[1] = MyOrderModel(buy.trader, buy.side, buy.step, buy.limit, 1)
    market.sellqueue.items[1] = MyOrderModel(2, -1, 1, 50.0, 2)
    next = step!(market, 2)
    @test next.matched == 0 && next.filled == 1 && next.dealer == -1
    @test market.dealer.shares == 2 && market.dealer.cash == 50
    @test market.waiting[1] && !market.waiting[2]
end
