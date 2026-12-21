# After a fill, probabilities are relative to the side of the trader's completed order.
struct AfterFillPolicy
    stay::Float64
    reverse::Float64
    neutral::Float64

    function AfterFillPolicy(; stay::Real, reverse::Real, neutral::Real)

        # Accept probability triples on the simplex, including deterministic choices.
        probabilities = Float64.((stay, reverse, neutral))
        if !all(p -> 0 <= p <= 1, probabilities) || !isapprox(sum(probabilities), 1; atol=1e-14, rtol=0)
            throw(ArgumentError("stay, reverse and neutral must be probabilities summing to one"))
        end
        return new(probabilities...)
    end
end

const ROUTED_AFTER_FILL = AfterFillPolicy(stay=0.5, reverse=0.5, neutral=0)

"""
    afterfilldistance(policy, rng, endpoint)

Draw the next rung relative to the side just filled, conditional on the trader remaining in the market.

### Arguments
The policy assigns probabilities to staying, reversing and returning to neutral.
The endpoint is the positive distance from neutral to the buy or sell end.

### Returns
A positive endpoint for staying, a negative endpoint for reversing, or zero for neutral.

### Example
A seller receiving a positive distance remains at the sell end on the next update.

### Throws
The policy constructor rejects invalid probabilities.
"""
function afterfilldistance(policy::AfterFillPolicy, rng, endpoint)

    # Preserve the fair coin and its exact random stream for the archived reference markets.
    if policy == ROUTED_AFTER_FILL
        if rand(rng, Bool)
            return -endpoint
        end
        return endpoint
    end

    # Equal neutral probabilities use the same interval of the uniform draw.
    u = rand(rng)
    if u < policy.neutral
        return 0
    elseif u < policy.neutral + policy.reverse
        return -endpoint
    end
    return endpoint
end

# Two local trading populations share the displayed quotes for one asset.
struct TwoExchangePilot
    markets::NTuple{2, MySocialMarketModel}
    order_rng::Xoshiro
    reset_rng::Xoshiro
    resets::NTuple{2, Vector{Int}}
    order_size::Int
    after_fill::AfterFillPolicy
end

# A separate clock for new submissions carries an unsent decision, never a queued order.
struct SubmissionClock
    probability::Float64
    streams::NTuple{2,Xoshiro}
    deferred::NTuple{2,Vector{Int8}}
end

"""
    SubmissionClock(mean_seconds, seed, seats)

### Arguments
The mean number of eligible seconds until submission is at least one. The seed identifies
independent opportunity streams for the two venues. The tuple of seat counts sizes their records.

### Returns
A clock that keeps a ready trader at its chosen endpoint until an opportunity arrives or it leaves.

### Example
`SubmissionClock(10, 1701, (256, 256))`

### Throws
An invalid mean wait raises an ArgumentError.
"""
function SubmissionClock(mean_seconds::Int, seed::Int, seats::Tuple{Int,Int})

    # A Bernoulli opportunity each second gives a geometric wait, counting the first eligible second.
    if mean_seconds < 1
        throw(ArgumentError("mean submission wait must be at least one second"))
    end
    return SubmissionClock(1 / mean_seconds, (Xoshiro(2_000_000 + seed), Xoshiro(3_000_000 + seed)),
        (zeros(Int8, seats[1]), zeros(Int8, seats[2])))
end

"""
    submissionopportunities!(clock, home, market, orders, t)

### Arguments
Apply the home venue's clock to the traders' new decisions in second `t`.

### Returns
Updates the intentions passed to order placement and the visible end colors of deferred traders.

### Example
Pass the clock to `routingstep!(pilot, t; submission_clock=clock)`.

### Throws
An inconsistent seat count raises a DimensionMismatch.
"""
function submissionopportunities!(clock::SubmissionClock, home, market, orders, t)

    # Draw once per seat even when it is idle, so matched runs share opportunity times.
    held = clock.deferred[home]
    endpoint = div(market.number_of_colors - 1, 2)
    for seat in eachindex(orders, held)
        open = rand(clock.streams[home]) < clock.probability

        # Restore an unsent decision after the ordinary color update, only for the same resident.
        if held[seat] != 0 && market.born[seat] < t - 1
            orders[seat] = held[seat]
            market.colors[seat] = held[seat] * endpoint
        end
        held[seat] = 0

        # An existing limit order keeps its place. New unsent orders receive no rank or limit.
        if !open && orders[seat] != 0 && !market.waiting[seat]
            held[seat] = orders[seat]
            orders[seat] = 0
        end
    end
    return nothing
end

"""
    TwoExchangePilot(a, b; seed=1, order_size=1, after_fill=ROUTED_AFTER_FILL)

Connect two newly built local markets through automatic order routing. Traders keep their home
cash, shares, and social graph. A submitted order keeps its original limit until it fills or expires.

### Arguments
The two markets each supply a separate population and dealer. The seed controls arrival
order across the two populations and the continuing trader's choice after a fill.
The default policy assigns equal probability to staying and reversing.
The positive integer order size is fixed for the life of the pilot. Both dealers quote
per-share prices for that many shares and fill each order in full.

### Returns
A two-exchange pilot ready for its first second.

### Example
Call `routingstep!(TwoExchangePilot(a, b), 1)` for two fresh limit-order markets.

### Throws
An ArgumentError indicates a shared market, an existing order history, or incompatible rules.
"""
function TwoExchangePilot(a::MySocialMarketModel, b::MySocialMarketModel; seed::Int=1, order_size::Int=1,
    after_fill::AfterFillPolicy=ROUTED_AFTER_FILL)

    # A common order quantity stays fixed even for orders carried across several seconds.
    if order_size < 1
        throw(ArgumentError("the number of shares per order must be positive"))
    end

    # Each population trades against two distinct dealers and reads its own visible colors.
    if a === b || a.dealer === b.dealer
        throw(ArgumentError("two exchanges require separate markets and dealers"))
    end

    # Require fresh queues so previously assigned arrival ranks cannot collide across markets.
    for m in (a, b)

        # The pilot uses one outstanding limit order per trader.
        if m.steps != 0 || !isempty(m.buyqueue) || !isempty(m.sellqueue) ||
            !(m.fill isa LimitPriceFill && m.reading isa ReadColors)
            throw(ArgumentError("start with two fresh visible-color limit-order markets"))
        end
    end

    # Use independent random streams for order arrival and post-fill decisions.
    rng = Xoshiro(seed)
    return TwoExchangePilot((a,b), Xoshiro(rand(rng, UInt64)), Xoshiro(rand(rng, UInt64)),
        (zeros(Int, length(a.cash)), zeros(Int, length(b.cash))), order_size, after_fill)
end

"""
    dealerquotes(pilot)

Compute the public per-share bid and ask for the pilot's order size.

### Arguments
Each dealer in the pilot supplies its current cash and inventory.

### Returns
The highest bid, lowest ask, and their midpoint. If both dealers must retain their last share,
the ask is infinite and the available bid supplies the reference price.

### Example
Use `dealerquotes(pilot).ask` to read the public ask before submitting orders.
"""
function dealerquotes(pilot::TwoExchangePilot)

    # An order of q shares sees the cash divided by the dealer's inventory after transferring q shares.
    q = pilot.order_size
    bid = 0.0
    ask = Inf

    # Form each local dealer quote from that dealer alone.
    for market in pilot.markets

        # Combine the executable prices for an entire order across dealers.
        dealer = market.dealer
        bid = max(bid, dealer.cash / (dealer.shares + q))

        # Remove an ask when a sale would consume the dealer's last share.
        if dealer.shares - q >= 1

            # The inventory floor is one physical share at every order size.
            ask = min(ask, dealer.cash / (dealer.shares - q))
        end
    end

    # The public midpoint marks the shared asset for local price-sensitive and exit rules.
    reference = bid
    if isfinite(ask)

        # Both sides are displayed, so their midpoint is defined.
        reference = (bid + ask) / 2
    end
    return (; bid, ask, reference)
end

"""
    routingstep!(pilot, t; headline_moves=(nothing, nothing), cross_venue=true,
                 a_submissions=nothing, b_submissions=nothing)

Advance both populations one second. One broker visits live orders in their original arrival
order. For each order it compares the dealers' current executable prices, respecting the
order limit and each dealer's capacity. On equal quotes it uses the trader's home dealer.

### Arguments
The step number must follow both local clocks. Optional headline responses are local
per-seat vectors of -1, 0, or 1. Set `cross_venue=false` to keep the same public quotes while
sending every order to its home dealer. The optional order vectors `a_submissions` and
`b_submissions` record new submissions by home exchange before either dealer fills any order.
A `submission_clock` defers a trader's new order until its next opportunity. An optional
`observe_decisions` callback reads each home population's decision before order placement.

### Returns
Opening public quotes, public quotes for the next second, every fill with its trader,
home market, executing dealer, side, per-share price, submission step, arrival rank and filled quantity, and the
numbers of new buy and sell orders submitted across both populations in this second.

### Example
Use `routingstep!(pilot, 1).fills` to inspect the first second's trades.

### Throws
An ArgumentError indicates an incorrect clock or an invalid local signal vector.
"""
function routingstep!(pilot::TwoExchangePilot, t::Int; headline_moves=(nothing, nothing),
    cross_venue::Bool=true, a_submissions::Union{Nothing,Vector{MyOrderModel}}=nothing,
    b_submissions::Union{Nothing,Vector{MyOrderModel}}=nothing, submission_clock=nothing,
    observe_decisions=nothing)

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
    local_ranks = (sort(ranks[1:n_a]), sort(ranks[n_a+1:end]))
    orders = (zeros(Int,n_a), zeros(Int,length(markets[2].cash)))
    pending = Tuple{Int,MyOrderModel}[]
    submitted_buys = submitted_sells = 0

    # Each group reads its local colors and forms limit orders from the common opening quotes.
    for (home, market) in pairs(markets)
        submissions = (a_submissions, b_submissions)[home]

        # A missing ask leaves the public bid as the only available reference for a new limit.
        buy_reference = opening.ask

        # Use a finite limit reference while both asks are unavailable.
        if !isfinite(buy_reference)
            buy_reference = opening.reference
        end

        # Update local intentions and place new orders with their common arrival positions.
        SocialGraphMarkets._updatesocial!(market, orders[home], nothing, nothing, pilot.resets[home], headline_moves[home])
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
    return (; opening, next_quotes, fills, submitted_buys, submitted_sells)
end
