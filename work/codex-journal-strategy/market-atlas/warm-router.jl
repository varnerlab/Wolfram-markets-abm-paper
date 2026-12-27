# Each running market owns all its storage. No buffers are indexed by thread id.
const FillRecord = @NamedTuple{home::Int, venue::Int, trader::Int, side::Int, price::Float64, submitted::Int, rank::Int, quantity::Int}
const Ticket = Tuple{Int,MyOrderModel}
struct RouteScratch
    permutation::Vector{Int}
    first_venue::Vector{Bool}
    ranks::NTuple{2,Vector{Int}}
    visits::NTuple{2,Vector{Int}}
    orders::NTuple{2,Vector{Int}}
    active::BitVector
    arrivals::Vector{Ticket}
    pending::Vector{Ticket}
    remaining::Vector{Int}
    fills::Vector{FillRecord}
end

# Allocate for two equally sized exchanges and at most one queued order per seat.
function RouteScratch(n::Int)
    @assert n > 0
    pair(k) = (zeros(Int,k),zeros(Int,k))
    return RouteScratch(zeros(Int,2n),fill(false,2n),pair(n+1),pair(n),pair(n),
        falses(2n),Vector{Ticket}(undef,2n),sizehint!(Ticket[],2n),zeros(Int,2),sizehint!(FillRecord[],2n))
end

# Preserve the exact permutation while replacing the two sorted slices with one scan.
function arrival_ranks!(w,rng)
    randperm!(rng,w.permutation)
    flags = fill!(w.first_venue,false)
    n = length(flags) ÷ 2

    # The first half of the shuffled ranks belongs to the first exchange.
    @inbounds for i in 1:n
        flags[w.permutation[i]] = true
    end

    a,b = w.ranks
    ia = ib = 1

    # Advance only the owning venue. An extra slot absorbs writes after a venue fills.
    @inbounds for rank in eachindex(flags)
        a[ia] = rank
        b[ib] = rank
        ia += flags[rank]
        ib += !flags[rank]
    end
    return nothing
end

# Keep the study's Fisher-Yates shuffle and scalar draws even for seats that cannot trade.
function arrivals!(w,m,h,t,reference,bid)
    visits = w.visits[h]
    ranks = w.ranks[h]
    orders = w.orders[h]
    n = length(visits)
    buy = SocialGraphMarkets._orderlimit(m.fill,1,reference)
    sell = SocialGraphMarkets._orderlimit(m.fill,-1,bid)

    # Price-sensitive activity draws occur even in the all-social configuration.
    @inbounds for i in 1:n
        visits[i] = i
        rand(m.pricerng)
    end

    # Shuffle local seat numbers in the original order.
    @inbounds for k in n:-1:2
        j = 1 + floor(Int,rand(m.orderrng)*k) # uniform seat among the first k
        visits[k],visits[j] = visits[j],visits[k]
    end

    buys = sells = 0

    # Record eligible orders at their exact arrival ranks, before cancellations.
    @inbounds for k in 1:n
        i = visits[k]
        side = orders[i]

        # Pending orders retain priority and block new submissions.
        if side == 0 || m.waiting[i]
            continue
        end

        # An order covers one share at the opening reference.
        if side > 0
            m.cash[i] >= reference || continue
            buys += 1
        else
            m.holdings[i] >= 1 || continue
            sells += 1
        end

        # Only marked slots are read during this second.
        rank = ranks[k]
        m.waiting[i] = true
        w.active[rank] = true
        w.arrivals[rank] = (h,MyOrderModel(i,side,t,ifelse(side>0,buy,sell),rank))
    end
    return buys,sells
end

# Publish only social states and reuse last step's arrays. Entry still uses the study routine.
function publish!(m,t,orders,price)
    copyto!(m.lastorders,orders)
    copyto!(m.lastcolors,m.colors)
    replaced = 0

    # The configured exit rule is ExitWhenEmpty. Check seats in their original order.
    @inbounds for i in eachindex(m.cash)

        # Reset both the account and its public signals at entry.
        if m.born[i] < t && (m.holdings[i] < 1 || m.cash[i] < price)
            SocialGraphMarkets._enter!(m,i,t,price)
            replaced += 1
        end
    end

    # A replacement cannot inherit the predecessor's unfilled order.
    if replaced>0

        # Retain the relative priority of the remaining traders.
        for q in (m.buyqueue,m.sellqueue)
            filter!(o -> m.born[o.trader] != t,q.items)
        end
    end
    m.steps = t
    return replaced
end

# This callback is limited to the ordinary scaling run with two active news readers.
function fast_step!(update!,w,state,t,event;max_news_probability)
    pilot = state.pilot
    markets = pilot.markets
    @assert state.submission_clock === nothing && pilot.order_size == 1
    @assert markets[1].steps+1 == markets[2].steps+1 == t

    # Apply both dealer shocks and allocate the offered inventories.
    for (market,rng) in zip(markets,state.shocks)
        market.dealer.cash *= exp(state.sigma * randn(rng))
    end
    state.prepare!(pilot,t)
    first_moves = state.readers(markets[1],t;max_probability=max_news_probability)
    moves = event(pilot,state.readers,t,first_moves)
    opening = dealerquotes(pilot)
    reference = isfinite(opening.ask) ? opening.ask : opening.reference

    # Reject incompatible entry distributions before changing the social state.
    for (h,m) in pairs(markets)
        @assert iszero(m.entrymix.pricesensitive) && length(moves[h]) == length(m.cash) == length(w.orders[h])
    end
    update!(pilot,w.orders,moves)
    arrival_ranks!(w,pilot.order_rng)
    pending = empty!(w.pending)
    fill!(w.active,false)
    submitted_buys = submitted_sells = 0

    # The previous queues hold only earlier seconds. New orders use the separate rank slots.
    for (home,market) in pairs(markets)
        buys,sells = arrivals!(w,market,home,t,reference,opening.bid)
        submitted_buys += buys
        submitted_sells += sells
        SocialGraphMarkets._cancelorders!(market,t)
        fill!(pilot.resets[home],0)

        # Retrieve older unexpired orders from both sides of this book.
        for queue in (market.buyqueue,market.sellqueue)

            # Carry the home dealer identity with each pending order.
            for order in queue.items
                push!(pending,(home,order))
            end
            empty!(queue.items)
        end
        w.remaining[home] = market.dealer.limit
    end

    # Only old orders require sorting. New arrivals are already in global visit order.
    sort!(pending;by=p -> (p[2].step,p[2].rank))
    rank = findfirst(w.active)

    # Visit only ranks that produced orders.
    while rank !== nothing
        push!(pending,w.arrivals[rank])
        rank = findnext(w.active,rank+1)
    end

    # The fills returned here are valid until this market's next step.
    remaining = w.remaining
    fills = empty!(w.fills)
    q = 1

    # Each order sees dealer inventories after all earlier fills.
    for (home, order) in pending

        # Home quotes win exact ties. Positive side means that the trader buys from the dealer.
        venue = 0
        best = Inf * order.side # +Inf for a buyer seeking a lower ask, -Inf for a seller seeking a higher bid

        # Visit the home dealer first to break ties without drawing another random number.
        for candidate in (home, 3-home) # home identifiers are 1 and 2

            # A depleted per-second quota or insufficient inventory makes this quote unavailable.
            dealer = markets[candidate].dealer

            # Skip dealers that cannot complete the whole order and retain one physical share.
            if remaining[candidate] == 0 || dealer.shares - q * order.side < 1
                continue
            end

            # Compare the price of this fill against the best price found so far.
            price = dealer.cash / (dealer.shares - q * order.side)

            # A strict comparison keeps the home dealer on a tie.
            if order.side * price < order.side * best

                # Minimizing side times price selects the lowest ask or highest bid.
                venue = candidate
                best = price
            end
        end

        # An order outside its limit remains a single live order at its original priority.
        market = markets[home]

        # Test whether a dealer is available at the investor’s limit price or better.
        if venue == 0 || !SocialGraphMarkets._cantrade(market.fill::SocialGraphMarkets.LimitPriceFill, market, order, best)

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

        # Reject an execution the investor cannot cover at the selected quote.
        if (order.side == 1 && market.cash[seat] < q * best) || (order.side == -1 && market.holdings[seat] < q)
            continue
        end

        # Settle only against the chosen dealer and retain the decision origin on the fill.
        SocialGraphMarkets._settleshare!(market, seat, markets[venue].dealer, order.side, best, q)
        remaining[venue] -= 1
        push!(fills, (; home, venue, trader=seat, order.side, price=best, submitted=order.step, order.rank, quantity=q))
    end

    # Record each fill under the occupant who made it, before the exit test.
    state.record!(markets,fills,t)

    # All trades are complete before either population publishes new colors or replaces traders.
    next_quotes = dealerquotes(pilot)

    # Value both populations at the same reference price when checking exits.
    for (home, market) in pairs(markets)
        state.entries[] += publish!(market,t,w.orders[home],next_quotes.reference)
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
