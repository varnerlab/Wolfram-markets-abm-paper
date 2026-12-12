@testset "orders conserve cash and shares" begin
    market = smallmarket()
    shares = sum(market.holdings) + market.dealer.shares
    cash = sum(market.cash) + market.dealer.cash
    product = market.dealer.cash * market.dealer.shares
    rng = Xoshiro(3)
    for t in 1:200
        orders = rand(rng, -1:1, 1024)
        before = (dealerprice(market.dealer), market.dealer.shares)
        SocialGraphMarkets._placeorders!(market, orders, t)
        SocialGraphMarkets._cancelorders!(market, t)
        SocialGraphMarkets._matchorders!(market)
        filled = SocialGraphMarkets._dealerfill!(market)
        @test sum(market.holdings) + market.dealer.shares == shares
        @test sum(market.cash) + market.dealer.cash ≈ cash rtol = 1e-10
        @test market.dealer.cash * market.dealer.shares ≈ product rtol = 1e-10
        @test dealerprice(market.dealer) ≈ before[1] * (before[2] / (before[2] - filled.net))^2 rtol = 1e-10
        @test abs(filled.net) <= filled.filled <= market.dealer.limit
        @test all(>=(0), market.holdings) && all(>=(0.0), market.cash)
        @test market.dealer.shares >= 1.0
    end
end

@testset "place orders" begin
    market = smallmarket()                                  # the dealer's price is 100
    orders = rand(Xoshiro(5), -1:1, 1024)
    market.cash[1:20] .= 0.0                                # these players cannot pay for a share
    market.holdings[21:40] .= 0                             # these players own no share
    saved = copy(orders)
    lastorders = copy(market.lastorders)
    stream = copy(market.orderrng)
    placed = SocialGraphMarkets._placeorders!(market, orders, 7)
    backedbuys = [i for i in 1:1024 if orders[i] == 1 && market.cash[i] >= 100.0]
    backedsells = [i for i in 1:1024 if orders[i] == -1 && market.holdings[i] >= 1]
    buyers = [order.trader for order in market.buyqueue.items]   # the queue stores its orders in the field items, front first
    sellers = [order.trader for order in market.sellqueue.items]
    @test placed.buys == length(backedbuys) && placed.sells == length(backedsells)
    @test placed.rejected == count(!=(0), orders) - placed.buys - placed.sells
    @test placed.rejected > 0
    @test sort(buyers) == backedbuys && sort(sellers) == backedsells   # one order for each backed intention
    @test all(order -> order.side == 1 && order.step == 7, market.buyqueue.items)
    @test all(order -> order.side == -1 && order.step == 7, market.sellqueue.items)
    @test !issorted(buyers) && !issorted(sellers)                      # the orders join in a shuffled order
    @test orders == saved && market.lastorders == lastorders           # the intentions are left alone

    # the shuffle takes N - 1 = 1023 draws from the order stream, whatever the intentions are -
    for k in 1:1023
        rand(stream)
    end
    @test rand(stream) == rand(market.orderrng)
    stream = copy(market.orderrng)
    placed = SocialGraphMarkets._placeorders!(market, fill(0, 1024), 8)   # every player holds
    @test placed == (buys = 0, sells = 0, rejected = 0)
    for k in 1:1023
        rand(stream)
    end
    @test rand(stream) == rand(market.orderrng)
end

@testset "a Buy order without the cash is rejected" begin
    # placing: a Buy needs the cash for one share at the dealer's price of 100, and a Sell needs one share -
    market = smallmarket()
    orders = fill(0, 1024)
    orders[5] = 1
    orders[6] = 1
    orders[7] = -1
    market.cash[5] = 99.0
    market.cash[6] = 100.0
    market.holdings[7] = 0
    placed = SocialGraphMarkets._placeorders!(market, orders, 1)
    @test placed == (buys = 1, sells = 0, rejected = 2)
    @test market.buyqueue.items == [MyOrderModel(6, 1, 1, Inf)] && isempty(market.sellqueue)

    # matching: a buyer who can no longer pay the dealer's price is removed, and the Sell order waits -
    market = smallmarket()
    push!(market.buyqueue, MyOrderModel(1, 1, 1, Inf))
    push!(market.sellqueue, MyOrderModel(2, -1, 1, -Inf))
    market.cash[1] = 50.0
    result = SocialGraphMarkets._matchorders!(market)
    @test result == (matched = 0, canceled = 0, rejected = 1)
    @test isempty(market.buyqueue) && market.sellqueue.items == [MyOrderModel(2, -1, 1, -Inf)]

    # the dealer: a buyer with exactly the dealer's price cannot pay the fill price W / (Q - 1), which is higher -
    market = smallmarket()
    push!(market.buyqueue, MyOrderModel(3, 1, 1, Inf))
    market.cash[3] = 100.0
    filled = SocialGraphMarkets._dealerfill!(market)
    @test filled == (net = 0, filled = 0, rejected = 1)
    @test isempty(market.buyqueue) && market.cash[3] == 100.0 && market.holdings[3] == 10
end

@testset "an old order is canceled" begin
    market = smallmarket()                                  # patience is 5 steps
    push!(market.buyqueue, MyOrderModel(1, 1, 1, Inf))
    push!(market.buyqueue, MyOrderModel(2, 1, 3, Inf))
    push!(market.sellqueue, MyOrderModel(3, -1, 2, -Inf))
    push!(market.sellqueue, MyOrderModel(4, -1, 4, -Inf))
    @test SocialGraphMarkets._cancelorders!(market, 5) == 0   # the oldest order has waited 4 steps
    @test SocialGraphMarkets._cancelorders!(market, 6) == 1   # the Buy order of step 1 has waited 5 steps
    @test market.buyqueue.items == [MyOrderModel(2, 1, 3, Inf)] && length(market.sellqueue) == 2
    @test SocialGraphMarkets._cancelorders!(market, 7) == 1   # the Sell order of step 2
    @test market.sellqueue.items == [MyOrderModel(4, -1, 4, -Inf)]
    @test SocialGraphMarkets._cancelorders!(market, 9) == 2
    @test isempty(market.buyqueue) && isempty(market.sellqueue)
end

@testset "a trader does not trade with itself" begin
    # trader 7's older Buy order is canceled, and trader 8's Buy order then trades with trader 7's Sell order -
    market = smallmarket()
    push!(market.buyqueue, MyOrderModel(7, 1, 1, Inf))
    push!(market.buyqueue, MyOrderModel(8, 1, 2, Inf))
    push!(market.sellqueue, MyOrderModel(7, -1, 2, -Inf))
    result = SocialGraphMarkets._matchorders!(market)
    @test result == (matched = 1, canceled = 1, rejected = 0)
    @test isempty(market.buyqueue) && isempty(market.sellqueue)
    @test market.cash[8] == 900.0 && market.holdings[8] == 11   # one share at the dealer's price of 100
    @test market.cash[7] == 1100.0 && market.holdings[7] == 9
    @test market.dealer.cash == 512000.0 && market.dealer.shares == 5120.0

    # trader 7's older Sell order is canceled, and its Buy order waits -
    market = smallmarket()
    push!(market.buyqueue, MyOrderModel(7, 1, 3, Inf))
    push!(market.sellqueue, MyOrderModel(7, -1, 2, -Inf))
    result = SocialGraphMarkets._matchorders!(market)
    @test result == (matched = 0, canceled = 1, rejected = 0)
    @test market.buyqueue.items == [MyOrderModel(7, 1, 3, Inf)] && isempty(market.sellqueue)
    @test market.cash[7] == 1000.0 && market.holdings[7] == 10
end

@testset "the dealer fills orders" begin
    # a Buy order: the dealer sells one share at W / (Q - 1) -
    market = smallmarket()                                  # W = 512,000 and Q = 5,120, a price of 100
    push!(market.buyqueue, MyOrderModel(1, 1, 1, Inf))
    filled = SocialGraphMarkets._dealerfill!(market)
    @test filled == (net = 1, filled = 1, rejected = 0)
    @test market.cash[1] ≈ 1000.0 - 512000.0 / 5119.0 && market.holdings[1] == 11
    @test market.dealer.shares == 5119.0

    # a Sell order: the dealer buys one share at W / (Q + 1) -
    (W, Q) = (market.dealer.cash, market.dealer.shares)
    push!(market.sellqueue, MyOrderModel(2, -1, 1, -Inf))
    filled = SocialGraphMarkets._dealerfill!(market)
    @test filled == (net = -1, filled = 1, rejected = 0)
    @test market.cash[2] ≈ 1000.0 + W / (Q + 1.0) && market.holdings[2] == 9
    @test market.dealer.shares == 5120.0

    # the dealer never sells its last share: the other Buy orders wait in the queue -
    market = smallmarket()
    market.dealer.cash = 200.0
    market.dealer.shares = 2.0
    for i in 1:3
        push!(market.buyqueue, MyOrderModel(i, 1, 1, Inf))
    end
    filled = SocialGraphMarkets._dealerfill!(market)
    @test filled == (net = 1, filled = 1, rejected = 0)
    @test market.dealer.shares == 1.0 && length(market.buyqueue) == 2

    # the dealer fills at most limit orders in one step -
    market = smallmarket()
    limit = market.dealer.limit                             # 46 for 1,024 traders
    for i in 1:100
        push!(market.sellqueue, MyOrderModel(i, -1, 1, -Inf))
    end
    filled = SocialGraphMarkets._dealerfill!(market)
    @test filled == (net = -limit, filled = limit, rejected = 0)
    @test length(market.sellqueue) == 100 - limit
end

@testset "drop the orders of leaving traders" begin
    queue = MyQueue{MyOrderModel}([MyOrderModel(4, 1, 1, Inf), MyOrderModel(3, 1, 1, Inf), MyOrderModel(5, 1, 1, Inf), MyOrderModel(3, 1, 2, Inf),
        MyOrderModel(8, 1, 2, Inf), MyOrderModel(9, 1, 3, Inf), MyOrderModel(5, 1, 4, Inf), MyOrderModel(1, 1, 4, Inf)])
    popfirst!(queue)                                        # the queue no longer starts at the first stored place
    leaving = falses(10)
    leaving[3] = true
    leaving[5] = true
    @test SocialGraphMarkets._dropseatorders!(queue, leaving) == 4
    @test queue.items == [MyOrderModel(8, 1, 2, Inf), MyOrderModel(9, 1, 3, Inf), MyOrderModel(1, 1, 4, Inf)]
    @test SocialGraphMarkets._dropseatorders!(queue, falses(10)) == 0 && length(queue) == 3
    push!(queue, MyOrderModel(2, 1, 5, Inf))                     # the queue still works as a queue
    @test peek(queue) == MyOrderModel(8, 1, 2, Inf) && length(queue) == 4
    @test SocialGraphMarkets._dropseatorders!(queue, trues(10)) == 4 && isempty(queue)
end
