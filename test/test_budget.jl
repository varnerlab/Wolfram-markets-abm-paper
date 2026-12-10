@testset "setstartingbudget!" begin
    market = smallmarket(; N = 64, exitrule = ExitWhenEmpty())
    cash = copy(market.cash)
    holdings = copy(market.holdings)
    @test setstartingbudget!(market, 2000.0, 20) === market
    @test market.cash == cash            # the players in the seats keep their cash
    @test market.holdings == holdings    # and their shares
    SocialGraphMarkets._enter!(market, 7, 1)
    @test market.cash[7] == 2000.0
    @test market.holdings[7] == 20
    @test_throws ArgumentError setstartingbudget!(market, NaN, 10)
    @test_throws ArgumentError setstartingbudget!(market, Inf, 10)
    @test_throws ArgumentError setstartingbudget!(market, -1.0, 10)
    @test_throws ArgumentError setstartingbudget!(market, 1000.0, -1)
end
