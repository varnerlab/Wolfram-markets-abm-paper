# Reuse the original settlement code and the five-state reversal policy on each venue.
include("size-seats.jl")

# Project the uniform ordering of all seats onto just the traders submitting a new order.
function new_orders!(fresh,m,v,h,reference)
    buys = sells = 0

    # Preserve the cash test at the best displayed ask for each buyer.
    for i in v.ready
        side = sign(m.colors[i])
        @assert !iszero(side) && !m.waiting[i]

        # Sellers must own at least one share at submission.
        if side>0
            m.cash[i]>=reference || continue
            buys += 1
        else
            m.holdings[i]>=1 || continue
            sells += 1
        end
        m.waiting[i] = true
        push!(fresh,(h,i,side))
    end
    return buys,sells
end

# Only ranks relative to orders of the same age affect order priority.
function random_order!(pending,fresh,pilot,t,reference,bid)
    rule = pilot.markets[1].fill
    @assert rule==pilot.markets[2].fill
    buy_limit = SGM._orderlimit(rule,1,reference)
    sell_limit = SGM._orderlimit(rule,-1,bid)
    shuffle!(pilot.order_rng,fresh)

    # New orders follow every pending order from a previous step.
    for (rank,(home,i,side)) in enumerate(fresh)
        price = side>0 ? buy_limit : sell_limit
        push!(pending,(home,Engine.MyOrderModel(i,side,t,price,rank)))
    end
end

# Check the dormant seats, the order book and the conservative cash bounds against a full scan.
function verify_sparse(m,v)
    expected = Int[]

    # No seat can be frozen by the optimization at an endpoint or in a transient state.
    for i in eachindex(m.cash)
        x = m.lastcolors[i]

        # Confirm both phases of every implicit cycle directly from the policy.
        if v.sleeping[i]
            @assert !v.access[i] && abs(x)<2 && !m.waiting[i]
            @assert policy(m,i,x,0,0)==m.colors[i] && policy(m,i,m.colors[i],0,0)==x
        elseif !v.access[i]
            push!(expected,i)
        end
        @assert m.holdings[i]>=1 && v.low[cld(i,CHUNK)]<=m.cash[i]
    end
    @assert expected==sort(v.live)
    @assert sort([o.trader for q in (m.buyqueue,m.sellqueue) for o in q.items])==findall(m.waiting)
end

# Build separate scratch space for each simulation and retain the public random streams.
function efficient(c;legacy=false,check=false,counts=nothing)
    @assert c.reset=="reverse" && c.fixed && c.delay==1 && c.population==2c.side^2
    rng = Xoshiro(17_000_000+c.seed)
    w = Engine.RouteScratch(c.side^2)
    fresh = sizehint!(NTuple{3,Int}[],c.population)
    return function prepare(env)
        pilot = env.state.pilot
        check_inputs(pilot)
        areas = ntuple(h->work_area(pilot.markets[h],c.limit,rng,get(c,:reflect,false),counts,
            get(c,:redraw,false),get(c,:effective_J,c.social),Xoshiro(c.seed+32_000_000+h)),2)
        @assert !legacy || !get(c,:reflect,false)
        return (state,t,event;kwargs...)->size_step!(w,areas,fresh,state,t,event,Val(legacy),check)
    end
end

# Advance one second. Public input, queues, settlement, exits and reversals retain their original order.
function size_step!(w,areas,fresh,state,t,event,::Val{legacy},check) where legacy
    pilot = state.pilot
    markets = pilot.markets
    @assert state.submission_clock===nothing && pilot.order_size==1
    @assert markets[1].steps+1==markets[2].steps+1==t

    # Record the same exogenous dealer draws as the unmodified study.
    for (m,rng) in zip(markets,state.shocks)
        m.dealer.cash *= exp(state.sigma*randn(rng))
    end
    state.prepare!(pilot,t)
    opening = Engine.dealerquotes(pilot)
    reference = isfinite(opening.ask) ? opening.ask : opening.reference
    pending = empty!(w.pending)
    empty!(fresh)
    submitted_buys = submitted_sells = 0

    # The replay mode uses all dense random draws for comparisons with stored paths.
    if legacy
        Engine.arrival_ranks!(w,pilot.order_rng)
        fill!(w.active,false)
    end

    # Both exchanges receive the same entry distribution and use separate private draws.
    for (home,m) in pairs(markets)
        SGM.setentrymix!(m,event.entry.mixes[t])
        v = areas[home]
        r = home==1 ? state.readers : event.second_reader

        # Replay the original simulation or use independent geometric spacings and a shorter shuffle.
        if legacy
            moves = r(m,t;max_probability=event.max_probability)

            # Count only news actions that actually override a policy decision.
            for i in eachindex(moves)
                (m.waiting[i] || abs(m.lastcolors[i])==2) && continue
                event.sells[home] += moves[i]<0
                event.buys[home] += moves[i]>0
            end
            replay_update!(m,pilot.resets[home],moves,v,w.orders[home])
            buys,sells = Engine.arrivals!(w,m,home,t,reference,opening.bid)
        else
            moves = headlines!(r,m,v,t,event.max_probability,event,home)
            sparse_update!(m,pilot.resets[home],moves,v)
            buys,sells = new_orders!(fresh,m,v,home,reference)
        end
        submitted_buys += buys
        submitted_sells += sells
        SGM._cancelorders!(m,t)

        # Retrieve surviving orders in preparation for the same global time and rank sort.
        for queue in (m.buyqueue,m.sellqueue)

            # Attach each pending trader's home exchange to the order.
            for order in queue.items
                push!(pending,(home,order))
            end
            empty!(queue.items)
        end
        w.remaining[home] = m.dealer.limit
    end
    sort!(pending;by=p->(p[2].step,p[2].rank))

    # The priority of the recorded arrivals is a subsequence of the full shuffle.
    if legacy
        rank = findfirst(w.active)

        # Retain only actual order submissions.
        while rank!==nothing
            push!(pending,w.arrivals[rank])
            rank = findnext(w.active,rank+1)
        end
    else
        random_order!(pending,fresh,pilot,t,reference,opening.bid)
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
        if venue == 0 || !SGM._cantrade(market.fill::SGM.LimitPriceFill, market, order, best)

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
        SGM._settleshare!(market, seat, markets[venue].dealer, order.side, best, q)
        remaining[venue] -= 1
        push!(fills, (; home, venue, trader=seat, order.side, price=best, submitted=order.step, order.rank, quantity=q))
    end

    # Record each fill under the occupant who made it, before the exit test.
    state.record!(markets,fills,t)

    # All trades are complete before either population publishes new colors or replaces traders.
    next_quotes = Engine.dealerquotes(pilot)


    # Mark blocks requiring a closer exit check when accounts run low.
    for f in fills
        m = markets[f.home]
        v = areas[f.home]
        i = f.trader
        j = cld(i,CHUNK)
        v.low[j] = m.holdings[i]<1 ? -Inf : min(v.low[j],m.cash[i])
    end

    # Value every account at the same post-trade reference price.
    for (home,m) in pairs(markets)
        v = areas[home]
        state.entries[] += publish_size!(m,v,t,next_quotes.reference)

        # A full scan confirms all skipped blocks and the queue status in the software checks.
        if check && (t<=120 || t%300==0)
            verify_sparse(m,v)
            @assert all(i->m.cash[i]>=next_quotes.reference || m.born[i]==t,eachindex(m.cash))
        end
    end

    # Continuing investors reverse after settlement. Replacements retain the neutral start.
    for f in fills
        m = markets[f.home]

        # Reset relative to the endpoint, retaining the study's independent draw.
        if m.born[f.trader]<t
            pilot.resets[f.home][f.trader] = Engine.afterfilldistance(pilot.after_fill,pilot.reset_rng,2)
        end
    end
    return (;opening,next_quotes,fills,submitted_buys,submitted_sells)
end
