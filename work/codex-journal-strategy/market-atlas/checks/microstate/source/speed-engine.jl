# Use the study router and live news at all sizes. Isolate the study constants from the scorer.
module Engine
include("../../../../../../studies/figures/continuous-news.jl")

# Load the copy of the router that accepts a decision routine for both venues.
include("speed-router.jl")

# The timing counters are local to this single-threaded benchmark.
const TIMERS = zeros(UInt64,7)
function timed_route!(pilot::TwoExchangePilot, t::Int; headline_moves=(nothing, nothing),
    cross_venue::Bool=true, a_submissions::Union{Nothing,Vector{MyOrderModel}}=nothing,
    b_submissions::Union{Nothing,Vector{MyOrderModel}}=nothing, submission_clock=nothing,
    observe_decisions=nothing)

    # Time validation, quotes and the global random permutation together.
    start = time_ns()

    # Validate both local inputs before updating either population.
    markets = pilot.markets
    q = pilot.order_size
    if length(headline_moves) != 2
        throw(ArgumentError("supply one headline input for each population"))
    end

    # Check both step numbers and response vectors before placing an order.
    for (i, market) in pairs(markets)

        # Both clocks advance together, with one valid headline response per local seat.
        moves = headline_moves[i]

        # Fail before the first market changes when a clock or response is invalid.
        if market.steps + 1 != t || !(moves === nothing || (moves isa Vector{Int8} &&
            length(moves) == length(market.cash) && all(x -> -1 <= x <= 1, moves)))
            throw(ArgumentError("invalid step or headline input for population $i"))
        end
    end

    # Interleave the existing local seat shuffles into a single random sequence of arrivals.
    opening = dealerquotes(pilot)
    n_a = length(markets[1].cash)
    ranks = randperm(pilot.order_rng, n_a + length(markets[2].cash))

    # Separate assigning the sorted ranks from the global shuffle.
    now = time_ns()
    TIMERS[1] += now - start
    start = now

    local_ranks = (sort(ranks[1:n_a]), sort(ranks[n_a+1:end]))

    # Separate buffer creation and quote selection from rank assignment.
    now = time_ns()
    TIMERS[2] += now - start
    start = now

    orders = (zeros(Int,n_a), zeros(Int,length(markets[2].cash)))
    pending = Tuple{Int,MyOrderModel}[]
    submitted_buys = submitted_sells = 0

    # Each group reads its local colors and forms limit orders from the common opening quotes.
    for (home, market) in pairs(markets)

        # Attribute any work on the first queue to routing before the second population updates.
        now = time_ns()
        TIMERS[home==1 ? 3 : 6] += now - start
        start = now
        submissions = (a_submissions, b_submissions)[home]

        # A missing ask leaves the public bid as the only available reference for a new limit.
        buy_reference = opening.ask

        # Use a finite limit reference while both asks are unavailable.
        if !isfinite(buy_reference)
            buy_reference = opening.reference
        end

        # Measure only the update of social states and their resulting intentions.
        now = time_ns()
        TIMERS[3] += now - start
        start = now

        SocialGraphMarkets._updatesocial!(market, orders[home], nothing, nothing, pilot.resets[home], headline_moves[home])

        # Count the rest of order preparation in the order-handling category.
        now = time_ns()
        TIMERS[4] += now - start
        start = now

        SocialGraphMarkets._updatepricesensitive!(market, orders[home], nothing, opening.reference)

        # Only a fresh submission can be delayed. The broker still visits all outstanding orders below.
        if submission_clock !== nothing
            submissionopportunities!(submission_clock, home, market, orders[home], t)
        end

        # Record the deciding resident before order placement, dealer settlement or replacement.
        if observe_decisions !== nothing
            observe_decisions(home, market, orders[home], pilot.resets[home], t)
        end
        placed = SocialGraphMarkets._placeorders!(market, orders[home], t; buy_reference,
            sell_reference=opening.bid, visit_ranks=local_ranks[home], order_size=q)
        submitted_buys += placed.buys
        submitted_sells += placed.sells


        # Measure cancellation, queuing and settlement together.
        now = time_ns()
        TIMERS[5] += now - start
        start = now

        # Remove expired orders and clear the post-fill decisions that this second consumed.
        SocialGraphMarkets._cancelorders!(market, t)
        fill!(pilot.resets[home], 0)

        # Keep the home identity on every open buy and sell while the broker checks both venues.
        for queue in (market.buyqueue, market.sellqueue)

            # Unfilled orders will return to these same queues with their original time and rank.
            for order in queue.items

                # Keep the seat number local to the population that submitted this order.
                push!(pending, (home, order))

                # Count a submitted order once, including those that will have to wait for a fill.
                if submissions !== nothing && order.step == t
                    push!(submissions, order)
                end
            end
            empty!(queue.items)
        end
    end

    # Process the oldest submission first, breaking within-second ties by the global arrival rank.
    sort!(pending; by=p -> (p[2].step, p[2].rank))
    remaining = [market.dealer.limit for market in markets]
    fills = @NamedTuple{home::Int, venue::Int, trader::Int, side::Int, price::Float64, submitted::Int, rank::Int, quantity::Int}[]

    # Each order sees dealer inventories after all earlier fills.
    for (home, order) in pending

        # Home quotes win exact ties. Positive side means that the trader buys from the dealer.
        venue = 0
        best = Inf * order.side # +Inf for a buyer seeking a lower ask, -Inf for a seller seeking a higher bid

        # Visit the home dealer first to break ties without drawing another random number.
        for candidate in (home, 3-home) # home identifiers are 1 and 2

            # In the home-only comparison the broker can fill an order only at its home dealer.
            if !cross_venue && candidate != home
                continue
            end

            # A depleted per-second quota or insufficient inventory makes this quote unavailable.
            dealer = markets[candidate].dealer

            # Skip dealers that cannot complete the whole order and retain one physical share.
            if remaining[candidate] == 0 || dealer.shares - q * order.side < 1
                continue
            end

            # Compare the price of this fill against the best price found so far.
            price = dealer.cash / (dealer.shares - q * order.side)
            if order.side * price < order.side * best

                # Minimizing side times price selects the lowest ask or highest bid.
                venue = candidate
                best = price
            end
        end

        # An order outside its limit remains a single live order at its original priority.
        market = markets[home]
        if venue == 0 || !SocialGraphMarkets._cantrade(market.fill, market, order, best)

            # Return the order to its own side of the broker queue.
            queue = market.buyqueue

            # Sell orders wait with other pending sales.
            if order.side < 0
                queue = market.sellqueue
            end
            push!(queue, order)
            continue
        end

        # Enforce the trader's cash or share budget at the actual execution price.
        seat = order.trader
        market.waiting[seat] = false
        if (order.side == 1 && market.cash[seat] < q * best) || (order.side == -1 && market.holdings[seat] < q)
            continue
        end

        # Settle only against the chosen dealer and retain the decision origin on the fill.
        SocialGraphMarkets._settleshare!(market, seat, markets[venue].dealer, order.side, best, q)
        remaining[venue] -= 1
        push!(fills, (; home, venue, trader=seat, order.side, price=best, submitted=order.step, order.rank, quantity=q))
    end


    # Time publication of states and any replacement investors.
    now = time_ns()
    TIMERS[6] += now - start
    start = now

    # All trades are complete before either population publishes new colors or replaces traders.
    next_quotes = dealerquotes(pilot)
    for (home, market) in pairs(markets)
        SocialGraphMarkets._finishstep!(market, t, orders[home], next_quotes.reference, nothing, nothing)
    end

    # A continuing trader draws a destination relative to the side of the completed order.
    for fill in fills
        market = markets[fill.home]

        # A replacement trader starts neutral even if its predecessor filled this second.
        if market.born[fill.trader] < t

            # The color update multiplies this distance by the sign of the filled endpoint.
            endpoint = div(market.number_of_colors - 1, 2)
            pilot.resets[fill.home][fill.trader] = afterfilldistance(pilot.after_fill, pilot.reset_rng, endpoint)
        end
    end

    # Close the last timer after drawing the responses of continuing investors.
    now = time_ns()
    TIMERS[7] += now - start
    start = now

    return (; opening, next_quotes, fills, submitted_buys, submitted_sells)
end

# Draw ordinary news and dealer shocks in the same order as the six-day routing experiment.
function timed_step!(state, t, pulse; withdraw_half=false, submissions=(nothing, nothing), max_news_probability=1.0,
    observe_decisions=nothing)

    # A dealer's proportional cash shock has the same magnitude in dollars for any unit of shares.
    for (market,rng) in zip(state.pilot.markets,state.shocks)
        market.dealer.cash *= exp(state.sigma * randn(rng))
    end

    # The optional announcement withdrawal uses the desks' ordinary reserve accounts.
    if withdraw_half
        state.prepare!(state.pilot,t,true)
    else
        state.prepare!(state.pilot,t)
    end
    moves = state.readers(state.pilot.markets[1], t; max_probability=max_news_probability)
    headlines = (moves,nothing)

    # A scheduled feed can set entry policies and supply moves for the second exchange.
    if pulse !== nothing
        headlines = pulse(state.pilot,state.readers,t,moves)
    end
    return timed_route!(state.pilot,t; cross_venue=true, headline_moves=headlines,
        a_submissions=submissions[1], b_submissions=submissions[2], submission_clock=get(state, :submission_clock, nothing),
        observe_decisions)
end

# Use the same social coefficient for founders and every signed news score at entry.
function construct_inputs(c)
    base = continuoussettings()
    settings = merge(base.settings,(;conformity=c.social))
    mixes = Dict(score=>buildentrymix(merge(settings,(;lean=NEWS_BETA*score))) for score in keys(base.mixes))

    # Check that all three interior states receive the intended neighbor preference.
    for mix in values(mixes)
        @assert all(==(c.social),values(mix.conformity))
    end
    return (;settings,mixes,c.width)
end


# Reproduce size_pair with a variable side length and a per-seat dealer balance sheet.
function initial_state(inputs,c,seed)
    n = c.side^2
    p = merge(inputs.settings,(;kind=c.graph,side=c.side,holdings=10,cash=1000.0,
        depth=c.inventory/n,limit_per_trader=1.0))
    a = buildmarket(merge(p,(;seed,graphseed=seed)))
    b = buildmarket(merge(p,(;seed=20_000+seed,graphseed=20_000+seed)))

    # Check the accounts and order limits independently at both desks.
    for market in (a,b)
        @assert length(market.cash)==length(market.holdings)==market.dealer.limit==n
        @assert all(==(10),market.holdings) && all(==(1000.0),market.cash)
        @assert market.dealer.shares==c.inventory && market.dealer.cash==p.price*c.inventory
    end

    # Preserve the original random streams, news duration, and order size.
    pilot = TwoExchangePilot(a,b;seed=30_000+seed,order_size=1,after_fill=TIMING_POLICIES[Symbol(c.reset)])
    readers = newsreaders(seed,:bursts,:variable;seats=n,sessions=8)

    # A deferred decision has an independent opportunity each eligible second.
    delay = get(c,:delay,1)
    submission_clock = delay==1 ? nothing : SubmissionClock(delay,seed,(n,n))
    return (;pilot,submission_clock,readers,prepare! = postingrule(seed,inputs.width,"common"),
        shocks=(Xoshiro(40_000+seed),Xoshiro(50_000+seed)),sigma=DEALER_VOL/sqrt(252*FACTS_MINUTES*60))
end

# A finite expected audience changes only the probability of following a headline.
attention_chance(c) = DIRECT_RESPONSE*get(c,:budget,512)/c.population

# Preserve the warm-up, incoming policies and queue behavior of continuousopening.
function opening_state(inputs,c,stop,step!)
    seed,graph,sessions = c.seed,c.graph,8
    state = initial_state(inputs,c,seed)
    a, b = state.pilot.markets
    @assert a.steps == b.steps == 0 && iszero(a.news) && iszero(b.news)
    @assert all(iszero, a.born) && all(iszero, b.born)

    # Share the public data while drawing attention and contrarian assignments independently.
    reader = newsreaders(20_000 + seed, :off, :variable; seats=length(b.born), sessions)
    reader.scores = state.readers.scores
    reader.entrant_chance = state.readers.entrant_chance
    @assert reader.attention_rng != state.readers.attention_rng && reader.entry_rng != state.readers.entry_rng
    history = [inputs.mixes[reader.scores[t]] for t in 1:stop]
    entry = EntryPulse(true, history, zeros(Int, 3), 0) # the first policy mix applies at second one
    event = WeightedEarnings(entry, reader, attention_chance(c), zeros(Int, 2), zeros(2),
        zeros(Int, 2), zeros(Int, 2), zeros(Int, 2))

    # Keep fill times with the two populations so that pending orders retain their history.
    last_fill = (zeros(Int, length(a.born)), zeros(Int, length(b.born))) # zero means no previous fill
    state = merge(state, (; last_fill))
    last_trade = dealerquotes(state.pilot).reference

    # Read the current headline before the broker handles each second of ordinary trading.
    for t in 1:stop
        step = step!(state, t, event; max_news_probability=event.max_probability)
        @assert a.entrymix === b.entrymix === history[t]

        # A departing investor's last trade does not belong to the new occupant of the seat.
        for trade in step.fills
            h, i = trade.home, trade.trader
            last_fill[h][i] = state.pilot.markets[h].born[i] == t ? 0 : t
        end

        # A minute without a trade retains the most recent transaction.
        if !isempty(step.fills)
            last_trade = last(step.fills).price
        end
    end
    @assert a.steps == b.steps == stop
    @assert all(event.eligible .> 0) && all(event.sells + event.buys .> 0)
    @assert reader.residents == count(reader.contrarians)
    @assert state.readers.residents == count(state.readers.contrarians)
    audit = (; seed, graph, seconds=stop, last_trade, eligible_a=event.eligible[1], eligible_b=event.eligible[2],
        expected_a=event.expected[1], expected_b=event.expected[2], actions_a=event.sells[1]+event.buys[1],
        actions_b=event.sells[2]+event.buys[2], contrarians_a=state.readers.residents, contrarians_b=reader.residents)
    return (; state, last_trade, reader, audit)
end


end

# All timings use the same previously simulated small-world case and standard policies.
using Statistics # report medians across repeated timings
function setup(side)
    case = (;side,seed=62716419,graph="smallworld",social=0.0,reset="reverse",
            width=0.375,inventory=2000,population=2side^2,budget=512)
    return (Engine.construct_inputs(case),case)
end
