# Skip a listener only when both phases of its policy cycle are invariant to every visibility draw.
include("library-generate.jl")

# Build the reverse edge list once to locate listeners affected by changes in displayed intentions.
function listener_area(m,limit,rng,replay)
    v = work_area(m,limit,rng)
    n = length(m.cash)
    start = zeros(Int,n+1)
    first_edge = zeros(Int,n)
    back = similar(v.links)

    # Count incoming edges and keep the original position of each listener's first edge.
    for (k,i) in enumerate(v.people)
        first_edge[i] = v.offset[k]

        # The extra slot stores the exclusive upper bound after the prefix sum.
        for j in m.graph.followed[i]
            start[j+1] += 1
        end
    end
    start[1] = 1
    cumsum!(start,start)
    @assert last(start)==length(back)+1
    cursor = copy(start)

    # Fill each reverse adjacency interval in original seat order.
    for i in v.people, j in m.graph.followed[i]
        back[cursor[j]] = i
        cursor[j] += 1
    end
    @assert cursor[1:end-1]==start[2:end]
    draws = zeros(Float64,replay ? length(v.links) : 0)
    return (;v...,start,back,first_edge,draws,listening=copy(v.people),drift=Int[],steady=fill(false,n))
end

# Put a seat back on its own update list exactly once after a relevant change.
@inline function restore_seat!(v,i)
    if v.sleeping[i]
        v.sleeping[i] = false
        push!(v.access[i] ? v.listening : v.live,i)
    end
end

# Generate independent Bernoulli opportunities from the distances between consecutive successes.
function listener_news!(r,m,v,t,p,event,h)
    score = r.scores[t]
    chance = p*abs(score)
    @assert 0<chance<1
    direction = Int8(sign(score))
    n = length(m.cash)

    # Each replacement draws its own interpretation in seat order, just as at initialization.
    @inbounds for i in v.births
        r.contrarians[i] = rand(r.entry_rng)<r.entrant_chance[t]
    end

    # Clear the previous sparse moves before scheduling this update.
    @inbounds for i in v.selected
        r.moves[i] = 0
    end
    empty!(v.selected)
    multiplier = -1/log1p(-chance) # an exponential waiting time rounded up is geometric
    i = 0

    # An occupied endpoint or a waiting order cannot react to the headline.
    while true
        i += 1+floor(Int,randexp(r.attention_rng)*multiplier)
        i>n && break
        (m.waiting[i] || abs(m.lastcolors[i])==2) && continue
        push!(v.selected,i)
        restore_seat!(v,i)
        s = r.contrarians[i] ? -direction : direction
        r.moves[i] = s
        event.sells[h] += s<0
        event.buys[h] += s>0
    end
    return r.moves
end

# Bound every possible signal from the most negative and most positive subsets of visible links.
@inline function invariant_step(m,i,s,x,lo,hi,d)
    low = -div(-lo+(d>>1),max(1,d)) # same half-away rounding as the original policy
    high = div(hi+(d>>1),max(1,d))
    @inbounds row = m.rules[i,s+2]+1

    # Every intermediate bin must give the same move, including the neutral signal.
    @inbounds for bin in low:high
        s+DIGITS[row,bin+3]==x || return false
    end
    return true
end

# Recreate the reference attention draws on demand and verify every omitted listener.
function replay_attention!(m,v,moves)

    # Draw one scalar per directed edge in the original listener order.
    @inbounds for k in eachindex(v.draws)
        v.draws[k] = rand(m.attentionrng)
    end

    # Compare each skipped update with both the actual visibility draw and the entire bin range.
    for i in v.people
        v.sleeping[i] || continue
        @assert !m.waiting[i] && moves[i]==0 && abs(m.lastcolors[i])<2 && abs(m.colors[i])<2
        seen = lo = hi = 0
        d = length(m.graph.followed[i])
        a = v.first_edge[i]

        # Accumulate all signed contributions without dropping invisible neighbors from the divisor.
        for k in a:a+d-1
            z = m.lastcolors[v.links[k]]
            lo += min(z,0)
            hi += max(z,0)
            seen += ifelse(v.draws[k]<v.weights[k],z,0)
        end
        @assert policy(m,i,m.lastcolors[i],seen,d)==m.colors[i]
        @assert invariant_step(m,i,m.lastcolors[i],m.colors[i],lo,hi,d)
    end
end

# Track whether the latest transition agrees with the value two updates ago.
function active_update!(m,reset,moves,v,::Val{replay}) where replay
    empty!(v.ready)
    empty!(v.drift)
    replay && replay_attention!(m,v,moves)
    remaining = 0

    # Listeners use the same visibility probabilities and the same private decision policy.
    @inbounds for i in v.listening
        s = m.lastcolors[i]
        old = m.colors[i]
        a = v.first_edge[i]
        d = length(m.graph.followed[i])
        seen = lo = hi = 0

        # Bound the signed sum while evaluating the actual signal.
        for k in a:a+d-1
            z = m.lastcolors[v.links[k]]
            lo += min(z,0)
            hi += max(z,0)
            uniform = replay ? v.draws[k] : rand(m.attentionrng)
            seen += ifelse(uniform<v.weights[k],z,0)
        end
        x = transition!(m,reset,moves,v,i,seen,d)
        old!=x && push!(v.drift,i)
        fixed = abs(s)<2 && abs(x)<2 && moves[i]==0 && invariant_step(m,i,s,x,lo,hi,d)

        # The two buffers must describe a cycle verified on two consecutive ordinary steps.
        if fixed && v.steady[i] && old==x
            v.sleeping[i] = true
        else
            remaining += 1
            v.listening[remaining] = i
        end
        v.steady[i] = fixed
    end
    resize!(v.listening,remaining)
    replay && sort!(v.ready) # the original sampler visits listeners in seat order
    remaining = 0

    # Other investors always use the neutral signal. They can still change what listeners see.
    @inbounds for i in v.live
        s = m.lastcolors[i]
        old = m.colors[i]
        x = transition!(m,reset,moves,v,i,0,0)
        old!=x && push!(v.drift,i)

        # Their reverse step is known directly from their policy at the neutral signal.
        if abs(s)<2 && abs(x)<2 && moves[i]==0 && (x==s || policy(m,i,x,0,0)==s)
            v.sleeping[i] = true
        else
            remaining += 1
            v.live[remaining] = i
        end
    end
    resize!(v.live,remaining)
end

# Confirm the active sets, cash bounds and queues by direct scans in the implementation tests.
function check_listeners(m,v)
    @assert sort(v.listening)==findall(v.access .& .!v.sleeping)
    @assert sort(v.live)==findall((.!v.access) .& .!v.sleeping)
    @assert sort([o.trader for q in (m.buyqueue,m.sellqueue) for o in q.items])==findall(m.waiting)

    # Only interior states may advance implicitly by swapping the two buffers.
    for i in eachindex(m.cash)
        @assert m.holdings[i]>=1 && v.low[cld(i,CHUNK)]<=m.cash[i]
        v.sleeping[i] || continue
        @assert abs(m.lastcolors[i])<2 && abs(m.colors[i])<2 && !m.waiting[i]

        # Verify both transitions of every nonlistener against the original policy.
        if !v.access[i]
            @assert policy(m,i,m.lastcolors[i],0,0)==m.colors[i]
            @assert policy(m,i,m.colors[i],0,0)==m.lastcolors[i]
        end
    end
end

# Update conservative lower bounds for the exit check after all fills.
function publish_listeners!(m,v,t,price)
    empty!(v.births)
    m.colors,m.lastcolors = m.lastcolors,m.colors # lastcolors now holds all newly displayed states
    n = length(m.cash)

    # A block can be skipped only if no resident can have exhausted cash or shares.
    @inbounds for j in eachindex(v.low)
        v.low[j]>=price && continue
        bound = Inf

        # Rescan flagged seats in their original order. Newborns draw independent policies.
        for i in (j-1)*CHUNK+1:min(j*CHUNK,n)
            if m.holdings[i]<1 || m.cash[i]<price
                SGM._enter!(m,i,t,price)
                push!(v.births,i)
                restore_seat!(v,i)
                push!(v.drift,i) # replacement can change both buffers
            end
            bound = min(bound,m.cash[i])
        end
        v.low[j] = bound
    end

    # Remove any pending order left by an exiting investor.
    if !isempty(v.births)

        # Each queue retains its relative age and arrival priority.
        for q in (m.buyqueue,m.sellqueue)
            filter!(o->m.born[o.trader]!=t,q.items)
        end
    end
    # Reset the two-phase test after entry even if the old occupant was still active.
    for i in v.births
        v.steady[i] = false
    end

    # Schedule followers for the next update only, after every state is published.
    @inbounds for i in v.drift

        # Each incoming edge identifies a listener whose next signal may differ.
        for pos in v.start[i]:v.start[i+1]-1
            j = v.back[pos]
            v.steady[j] = false
            restore_seat!(v,j)
        end
    end
    m.steps = t
    return length(v.births)
end

# Build separate scratch space for each simulation and retain the public random streams.
function fast_runner(c;replay=false,check=false)
    @assert c.reset=="reverse" && c.fixed && c.delay==1 && c.population==2c.side^2
    rng = Xoshiro(17_000_000+c.seed)
    w = Engine.RouteScratch(c.side^2)
    fresh = sizehint!(NTuple{3,Int}[],c.population)
    return function prepare(env)
        pilot = env.state.pilot
        check_inputs(pilot)
        areas = map(m->listener_area(m,c.limit,rng,replay),pilot.markets)
        return (state,t,event;kwargs...)->library_step!(w,areas,fresh,state,t,event,Val(replay),check)
    end
end

# Advance one second. Public input, queues, settlement, exits and reversals retain their original order.
function library_step!(w,areas,fresh,state,t,event,::Val{replay},check) where replay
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

    # Both exchanges receive the same entry distribution and use separate private draws.
    for (home,m) in pairs(markets)
        SGM.setentrymix!(m,event.entry.mixes[t])
        v = areas[home]
        r = home==1 ? state.readers : event.second_reader

        # Apply the direct news moves and update listeners whose policy can change.
        moves = listener_news!(r,m,v,t,event.max_probability,event,home)
        active_update!(m,pilot.resets[home],moves,v,Val(replay))
        buys,sells = new_orders!(fresh,m,v,home,reference)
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

    # Shuffle the newly submitted orders after every earlier order.
    random_order!(pending,fresh,pilot,t,reference,opening.bid)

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
        state.entries[] += publish_listeners!(m,v,t,next_quotes.reference)

        # A full scan confirms all skipped blocks and the queue status in the software checks.
        if check && (t<=120 || t%300==0)
            check_listeners(m,v)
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

# Record the same 26 minute columns as the full listener update.
function quick_history(c;replay=false,check=false)
    env = environment(c,0)
    return minutes(env,fast_runner(c;replay,check)(env))
end
