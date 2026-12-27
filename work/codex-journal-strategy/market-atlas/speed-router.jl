# Keep the study router intact except for one joint decision call across both exchanges.
function paired_route!(update!, pilot::TwoExchangePilot, t::Int; headline_moves=(nothing, nothing),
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

    # Both groups read the old states before any orders enter the queues.
    update!(pilot,orders,headline_moves)

    # Form limit orders at the common opening quotes.
    for (home, market) in pairs(markets)
        submissions = (a_submissions, b_submissions)[home]

        # A missing ask leaves the public bid as the only available reference for a new limit.
        buy_reference = opening.ask

        # Use a finite limit reference while both asks are unavailable.
        if !isfinite(buy_reference)
            buy_reference = opening.reference
        end

        # Update local intentions and place new orders with their common arrival positions.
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

# Draw ordinary news and dealer shocks in the same order as the six-day routing experiment.
function paired_step!(update!,state, t, pulse; withdraw_half=false, submissions=(nothing, nothing), max_news_probability=1.0,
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
    return paired_route!(update!,state.pilot,t; cross_venue=true, headline_moves=headlines,
        a_submissions=submissions[1], b_submissions=submissions[2], submission_clock=get(state, :submission_clock, nothing),
        observe_decisions)
end
