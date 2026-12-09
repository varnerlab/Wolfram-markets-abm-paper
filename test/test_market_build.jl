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
    @test_throws ArgumentError smallmarket(mix = (colors = 3, lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0))   # the market has 5 colors
end
