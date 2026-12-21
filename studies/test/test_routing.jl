# Use quiet populations so that the requested seats determine every test order.
@testset "A deferred decision has no live order until submission" begin

    # Only Alice has a signal. She starts one step below the buy endpoint.
    settings = merge(baselinesettings(), (; side=4, kind="grid", reading="color", fill="limit",
        news=0.0, pricesensitive=0.0, exit="closed", limit_per_trader=1.0))
    a = buildmarket(settings)
    b = buildmarket(merge(settings, (; seed=2)))
    pilot = TwoExchangePilot(a, b)
    a.rules .= rulenumber(zeros(Int, 9), 1)
    b.rules .= rulenumber(zeros(Int, 9), 1)
    a.colors[1] = 1
    alice = zeros(Int8, 16)
    alice[1] = 1
    clock = SubmissionClock(10, 1, (16, 16))
    closed = SubmissionClock(0.0, clock.streams, clock.deferred)
    opened = SubmissionClock(1.0, clock.streams, clock.deferred)
    @test_throws ArgumentError SubmissionClock(0, 1, (16, 16))

    # Two missed opportunities preserve the visible buy endpoint but give Alice no queue priority.
    for t in 1:2
        step = routingstep!(pilot, t; headline_moves=(alice, nothing), submission_clock=closed)
        @test step.submitted_buys == 0 && a.lastcolors[1] == 2
        @test !a.waiting[1] && isempty(a.buyqueue)
    end

    # A replacement inherits no delayed decision from the predecessor occupying its seat.
    replacement = deepcopy(pilot)
    replaced_clock = deepcopy(opened)
    SocialGraphMarkets._enter!(replacement.markets[1], 1, 2)
    step = routingstep!(replacement, 3; submission_clock=replaced_clock)
    @test step.submitted_buys == 0 && replaced_clock.deferred[1][1] == 0

    # The new order receives its limit and rank now and waits for dealer capacity.
    a.dealer.limit = b.dealer.limit = 0
    step = routingstep!(pilot, 3; submission_clock=opened)
    @test step.submitted_buys == 1 && a.waiting[1] && isempty(step.fills)
    order = only(a.buyqueue.items)
    @test order.step == 3

    # Closing the submission clock cannot stop a pending order from filling at its original rank.
    a.dealer.limit = b.dealer.limit = 1
    step = routingstep!(pilot, 4; submission_clock=closed)
    fill = only(step.fills)
    @test step.submitted_buys == 0 && fill.submitted == 3 && fill.rank == order.rank
    @test !a.waiting[1] && abs(pilot.resets[1][1]) == 2
end

@testset "Automatically routed dealer orders" begin

    # Place the same stock on two exchanges with different executable prices.
    settings = merge(baselinesettings(), (; side=4, kind="grid", reading="color", fill="limit",
        news=0.0, pricesensitive=0.0, exit="closed", limit_per_trader=1.0))
    a = buildmarket(settings)
    b = buildmarket(merge(settings, (; seed=2, graphseed=2)))
    a.dealer.cash = 100.02 * (a.dealer.shares - 1)
    b.dealer.cash = 100.01 * (b.dealer.shares - 1)
    a.rules .= rulenumber(zeros(Int,9),1)
    b.rules .= rulenumber(zeros(Int,9),1)
    pilot = TwoExchangePilot(a,b)
    home_only = deepcopy(pilot)
    alice = zeros(Int8,16)
    alice[1] = 1
    opening_a = (a.dealer.cash, a.dealer.shares)
    shares_before = b.dealer.shares
    cash_before = b.dealer.cash

    # Two upward moves carry Alice to the buy end and her order to B's lower ask.
    @test isempty(routingstep!(pilot,1; headline_moves=(alice,nothing)).fills)
    step2 = routingstep!(pilot,2; headline_moves=(alice,nothing))
    trade = only(step2.fills)
    @test (step2.submitted_buys, step2.submitted_sells) == (1,0)
    @test (trade.home, trade.venue, trade.trader, trade.side, trade.submitted) == (1,2,1,1,2)
    @test trade.price ≈ 100.01
    @test a.cash[1] ≈ 1000.0 - trade.price && a.holdings[1] == 11
    @test b.dealer.cash ≈ cash_before + trade.price && b.dealer.shares == shares_before - 1
    @test (a.dealer.cash, a.dealer.shares) == opening_a && all(==(10), b.holdings)
    @test abs(pilot.resets[1][1]) == 2 && !a.waiting[1]
    @test step2.next_quotes.ask ≈ 100.02 # B's next ask increased, so A now offers the lowest price.

    # The same trader sees B's lower ask in the home-only run and waits because A exceeds her limit.
    @test isempty(routingstep!(home_only,1; headline_moves=(alice,nothing), cross_venue=false).fills)
    local_step = routingstep!(home_only,2; headline_moves=(alice,nothing), cross_venue=false)
    @test local_step.opening == step2.opening
    @test isempty(local_step.fills) && home_only.markets[1].waiting[1]
    @test home_only.markets[2].dealer.shares == shares_before

    # A pair of identically priced dealers must split successive orders when the first quote moves.
    x = buildmarket(merge(settings,(; tolerance=0.1)))
    y = buildmarket(merge(settings,(; tolerance=0.1, seed=3)))
    x.rules .= rulenumber(zeros(Int,9),1)
    y.rules .= rulenumber(zeros(Int,9),1)
    twin = TwoExchangePilot(x,y)
    x.colors[1:2] .= 1
    two = zeros(Int8,16)
    two[1:2] .= 1
    trades = routingstep!(twin,1; headline_moves=(two,nothing)).fills
    @test [r.venue for r in trades] == [1,2]
    @test trades[1].price == trades[2].price && trades[1].rank < trades[2].rank

    # A sale from A must reach the highest bidder, including a dealer on the other exchange.
    x = buildmarket(settings)
    y = buildmarket(merge(settings,(; seed=4)))
    x.rules .= rulenumber(zeros(Int,9),1)
    y.rules .= rulenumber(zeros(Int,9),1)
    x.colors[1] = -1
    y.dealer.cash *= 1.01
    sell = -alice
    twin = TwoExchangePilot(x,y)
    sold = only(routingstep!(twin,1; headline_moves=(sell,nothing)).fills)
    @test sold.side == -1 && sold.venue == 2 && x.holdings[1] == 9

    # A dealer that filled its allowance must give way even while its posted inventory price is lower.
    x = buildmarket(merge(settings, (; tolerance=0.1)))
    y = buildmarket(merge(settings, (; tolerance=0.1, seed=4)))
    x.rules .= rulenumber(zeros(Int,9),1)
    y.rules .= rulenumber(zeros(Int,9),1)
    y.dealer.cash *= 0.95
    y.dealer.limit = 1
    x.colors[1:2] .= 1
    twin = TwoExchangePilot(x,y)
    buys = routingstep!(twin,1; headline_moves=(two,nothing)).fills
    @test [r.venue for r in buys] == [2,1]

    # Recheck an older waiting order at a new dealer quote without resubmitting it.
    x = buildmarket(settings)
    y = buildmarket(settings)
    x.rules .= rulenumber(zeros(Int,9),1)
    y.rules .= rulenumber(zeros(Int,9),1)
    twin = TwoExchangePilot(x,y)
    x.colors[1] = 2
    x.waiting[1] = true
    push!(x.buyqueue, MyOrderModel(1,1,1,99.0,1))
    @test isempty(routingstep!(twin,1).fills)
    y.dealer.cash = 98.0 * (y.dealer.shares - 1) # B now quotes an executable ask of 98.
    after_waiting = routingstep!(twin,2)
    improved = only(after_waiting.fills)
    @test (after_waiting.submitted_buys, after_waiting.submitted_sells) == (0,0)
    @test (improved.venue, improved.price, improved.submitted) == (2,98.0,1)
    @test !x.waiting[1] && isempty(x.buyqueue)

    # A waiting order survives unchanged while both dealer asks exceed its limit and expires at five steps.
    x = buildmarket(settings)
    y = buildmarket(settings)
    x.rules .= rulenumber(zeros(Int,9),1)
    y.rules .= rulenumber(zeros(Int,9),1)
    twin = TwoExchangePilot(x,y)
    x.waiting[1] = true
    x.colors[1] = 2
    push!(x.buyqueue, MyOrderModel(1,1,1,0.01,1))
    for t in 1:5

        # The unfilled order keeps its original submission and never appears in B's queue.
        @test isempty(routingstep!(twin,t).fills)
        @test length(x.buyqueue) == 1 && x.waiting[1] && isempty(y.buyqueue)
    end
    @test isempty(routingstep!(twin,6).fills) && isempty(x.buyqueue) && !x.waiting[1]
end

@testset "Fixed order quantities settle once at the per-share price" begin

    # Fix all policies at hold and let only the named traders reach an order rung.
    settings = merge(baselinesettings(), (; side=4, kind="grid", reading="color", fill="limit",
        news=0.0, pricesensitive=0.0, exit="closed", limit_per_trader=1.0))
    a = buildmarket(settings)
    b = buildmarket(settings)
    a.rules .= rulenumber(zeros(Int, 9), 1)
    b.rules .= rulenumber(zeros(Int, 9), 1)
    @test_throws ArgumentError TwoExchangePilot(a, b; order_size=0)
    pilot = TwoExchangePilot(a, b; order_size=5)
    a.colors[1:3] = [1,1,-1]
    moves = zeros(Int8, 16)
    moves[1:3] = [1,1,-1]
    a.cash[2] = 150.0
    a.holdings[3] = 4

    # Dealer B offers exactly five shares at 90 dollars each. Dealer A must keep its last share.
    a.dealer.shares = 5
    a.dealer.cash = 500
    b.dealer.shares = 6
    b.dealer.cash = 90
    @test dealerquotes(pilot).ask == 90
    a.dealer.limit = b.dealer.limit = 0
    first = routingstep!(pilot, 1; headline_moves=(moves,nothing))
    @test first.submitted_buys == 1 && first.submitted_sells == 0 && isempty(first.fills)
    order = only(a.buyqueue.items)

    # The same order fills in full on the next second and transfers equal cash and shares on both books.
    b.dealer.limit = 1
    step = routingstep!(pilot, 2)
    trade = only(step.fills)
    @test (trade.home, trade.venue, trade.quantity, trade.price, trade.submitted, trade.rank) == (1,2,5,90,1,order.rank)
    @test (a.cash[1], a.holdings[1], b.dealer.cash, b.dealer.shares) == (550,15,540,1)
    @test isempty(a.buyqueue) && !a.waiting[1] && step.next_quotes.ask == Inf

    # A sale goes to the highest bidder. Selling five shares gives the seller five times its quote.
    x = buildmarket(settings)
    y = buildmarket(settings)
    x.rules .= rulenumber(zeros(Int, 9), 1)
    y.rules .= rulenumber(zeros(Int, 9), 1)
    y.dealer.cash = 110 * (y.dealer.shares + 5)
    old_shares = y.dealer.shares
    old_cash = y.dealer.cash
    x.colors[1] = -1
    moves .= 0
    moves[1] = -1
    pilot = TwoExchangePilot(x,y; order_size=5)
    sale = only(routingstep!(pilot, 1; headline_moves=(moves,nothing)).fills)
    @test (sale.side, sale.quantity, sale.price, sale.venue) == (-1,5,110,2)
    @test (x.holdings[1], x.cash[1], y.dealer.shares, y.dealer.cash) == (5,1550,old_shares+5,old_cash-550)
end

@testset "Post-fill destination depends on the completed order's side" begin

    # Reject invalid probabilities and allow all three deterministic destinations.
    @test_throws ArgumentError AfterFillPolicy(stay=-0.1, reverse=0.1, neutral=1)
    @test_throws ArgumentError AfterFillPolicy(stay=0.5, reverse=0.5, neutral=0.1)
    @test_throws ArgumentError AfterFillPolicy(stay=NaN, reverse=0, neutral=1)
    settings = merge(baselinesettings(), (; side=4, kind="grid", reading="color", fill="limit",
        news=0.0, pricesensitive=0.0, exit="closed", limit_per_trader=1.0))
    modes = ((AfterFillPolicy(stay=1, reverse=0, neutral=0), 1),
        (AfterFillPolicy(stay=0, reverse=1, neutral=0), -1),
        (AfterFillPolicy(stay=0, reverse=0, neutral=1), 0))

    # A forced initial purchase and sale each test the next second's actual dealer order.
    for (policy, direction) in modes, initial_side in (-1, 1)
        a = buildmarket(settings)
        b = buildmarket(settings)
        a.rules .= rulenumber(zeros(Int,9),1)
        b.rules .= rulenumber(zeros(Int,9),1)
        a.colors[1] = initial_side
        moves = zeros(Int8,16)
        moves[1] = initial_side
        market = TwoExchangePilot(a,b; after_fill=policy)
        first_trade = only(routingstep!(market,1; headline_moves=(moves,nothing)).fills)
        @test first_trade.side == initial_side
        following = routingstep!(market,2)
        @test a.colors[1] == 2 * initial_side * direction # this test uses a five-rung ladder

        # A neutral reset permits the trader to resume its policy on the subsequent second.
        if direction == 0
            @test isempty(following.fills) && following.submitted_buys + following.submitted_sells == 0
            third = routingstep!(market,3; headline_moves=(moves,nothing))
            @test a.colors[1] == initial_side && isempty(third.fills)
        else
            @test only(following.fills).side == initial_side * direction
        end
    end
end
