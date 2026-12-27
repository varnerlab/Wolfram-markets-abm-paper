# Test which descriptions of the current market determine the next update for fixed inputs.
include("replay.jl")
const SEAT_FIELDS = (:cash,:holdings,:born,:colors,:lastcolors,:lastorders,:waiting,:pricesensitive,
    :mayfill,:average,:spread,:band,:window)

# Read the two private headline responses from the correct exchanges.
news_reader(x,h) = h==1 ? x.env.state.readers : x.env.event.second_reader

# Rotate complete investors among free listening seats with the same intention and headline response.
function rotate_seats!(x)
    state = x.env.state
    moves = Vector{Vector{Int}}()

    # Preserve the home exchange, all outstanding orders, the displayed state and the reset schedule.
    for (h,m) in pairs(state.pilot.markets)
        v = x.areas[h]
        r = news_reader(x,h)
        ids = collect(eachindex(m.cash))

        # Rotate in original seat order within each group. New entrants have yet to draw their news response.
        for s in -1:1, opposed in (false,true)
            same = [i for i in v.people if m.lastcolors[i]==s && !m.waiting[i] && m.born[i]<x.t &&
                r.contrarians[i]==opposed && iszero(state.pilot.resets[h][i])]
            ids[same] = circshift(same,1)
        end
        @assert isperm(ids) && m.lastcolors[ids]==m.lastcolors && r.contrarians[ids]==r.contrarians
        @assert all(i->ids[i]==i || (v.access[i] && !m.waiting[i] && !v.sleeping[i]),eachindex(ids))

        # Take each investor's policy, balances and private data to the new seat.
        m.rules .= m.rules[ids,:]

        # Preserve all remaining attributes of each occupant when moving the accounts.
        for field in SEAT_FIELDS
            resident = getproperty(m,field)
            resident .= resident[ids]
        end

        # Carry the execution history used by the trade counters with each investor.
        for counters in (state.record!.last[h],state.record!.side[h])
            counters .= counters[ids]
        end

        # Refresh the block minima used to skip accounts that cannot exit.
        for (j,block) in enumerate(Iterators.partition(eachindex(ids),CHUNK))
            v.low[j] = minimum(view(m.cash,block))
        end
        push!(moves,ids)
    end
    return moves
end

# Reduce displayed liquidity using the existing dealer transfer at the current reference value.
function move_to_reserve!(x)
    state = x.env.state
    offers = state.prepare!.normal!

    # Retain every dealer's total assets and cash per posted share.
    for (h,m) in pairs(state.pilot.markets)
        d = m.dealer
        cap = max(2.0,floor(d.shares/2)) # maintain the two-share minimum for each desk
        Engine.postfraction!(d,1.0,offers.idle_shares,offers.idle_cash,h;share_cap=cap)
    end
end

# Verify every invariant directly before consuming any new random numbers.
function compare_start(x,base,ids)
    state,ref = x.env.state,base.env.state
    @assert x.price==base.price && x.t==base.t && state.shocks==ref.shocks
    @assert state.pilot.order_rng==ref.pilot.order_rng && state.pilot.resets==ref.pilot.resets
    a,b = state.prepare!.normal!,ref.prepare!.normal!
    @assert a.rngs==b.rngs

    # Match investors by their former seat and check all unaltered inputs.
    for (h,m) in pairs(state.pilot.markets)
        old = ref.pilot.markets[h]
        idx = ids[h]
        @assert m.rules==old.rules[idx,:] && all(f->getproperty(m,f)==getproperty(old,f)[idx],SEAT_FIELDS)
        @assert m.lastcolors==old.lastcolors && m.waiting==old.waiting
        @assert m.buyqueue.items==old.buyqueue.items && m.sellqueue.items==old.sellqueue.items
        @assert m.graph.followed==old.graph.followed && m.graph.attention==old.graph.attention
        @assert x.areas[h].access==base.areas[h].access && m.attentionrng==old.attentionrng
        r,prior = news_reader(x,h),news_reader(base,h)
        @assert r.contrarians==prior.contrarians && r.scores==prior.scores && r.entry_rng==prior.entry_rng
        @assert r.attention_rng==prior.attention_rng && r.entrant_chance==prior.entrant_chance
        d,e = m.dealer,old.dealer
        @assert d.shares+a.idle_shares[h]==e.shares+b.idle_shares[h]
        @assert isapprox(d.cash+a.idle_cash[h],e.cash+b.idle_cash[h];rtol=1e-12)
        @assert isapprox(d.cash/d.shares,e.cash/e.shares;rtol=1e-12)
    end
end

# Measure changes before the broker acts. The private trial copy consumes the same next attention draws.
function next_choices(x)
    probe = deepcopy(x)
    event = probe.env.event
    t = probe.t+1 # first second of minute two
    decisions = Vector{Vector{Int}}()
    headlines = Vector{Vector{Int8}}()

    # No dealer input enters the policy update in this model.
    for (h,m) in pairs(probe.env.state.pilot.markets)
        v = probe.areas[h]
        moves = headlines!(news_reader(probe,h),m,v,t,event.max_probability,event,h)
        sparse_update!(m,probe.env.state.pilot.resets[h],moves,v)
        push!(decisions,copy(m.colors))
        push!(headlines,copy(moves))
    end
    return (;decisions,headlines)
end

# Resume settlement using the original simulator and record the next one-minute growth rate.
function continue_minute(x)
    state,event = x.env.state,x.env.event
    p = x.price
    fills = buys = sells = 0
    initial = nothing

    # Carry the last trade through any second with no execution.
    for t in x.t+1:x.t+60
        step = size_step!(x.w,x.areas,x.fresh,state,t,event,Val(false),false)
        p = isempty(step.fills) ? p : last(step.fills).price
        fills += length(step.fills)
        buys += step.submitted_buys
        sells += step.submitted_sells

        # Keep first-second results separate from later feedback and order reshuffling.
        if t==x.t+1
            initial = (;orders_first=step.submitted_buys+step.submitted_sells,
                net_first=step.submitted_buys-step.submitted_sells,filled_first=length(step.fills),
                first_bid=step.opening.bid,first_ask=step.opening.ask)
        end
    end
    return (;initial...,fills,buys,sells,close=p,g_per_minute=log(p/x.price)) # elapsed time is one minute
end

# Compare two interventions and the untouched restart at exactly the same boundary.
function examine(c)
    base,data = reproduce(c)
    reference = next_choices(base)
    records = NamedTuple[]

    # Work on independent copies of the entire saved state.
    for variant in ("restart","rotate","reserve")
        x = deepcopy(base)
        ids = [collect(eachindex(m.cash)) for m in x.env.state.pilot.markets]

        # Change one kind of information while preserving each investor's policy.
        if variant=="rotate"
            ids = rotate_seats!(x)
        elseif variant=="reserve"
            move_to_reserve!(x)
        end
        compare_start(x,base,ids)
        next = next_choices(x)
        @assert next.headlines==reference.headlines
        moved = sum(count(i->v[i]!=i,eachindex(v)) for v in ids)
        changes = sum(count(next.decisions[h].!=reference.decisions[h][ids[h]]) for h in 1:2)
        posted = sum(m.dealer.shares for m in x.env.state.pilot.markets)
        result = continue_minute(x)

        # The untouched restart must match the archived minute in both trading and prices.
        if variant=="restart"
            @assert changes==0 && result.close==data.price[2] && result.g_per_minute==data.g_per_minute[2]
            @assert result.fills==data.purchases[2]+data.sales[2] && (result.buys,result.sells)==(data.buys[2],data.sells[2])
        elseif variant=="reserve"
            @assert changes==0 && moved==0
        end
        push!(records,(;c.graph,c.seed,variant,moved,changes,posted,result...))
    end
    return records
end

# Keep all four preselected comparisons, regardless of the direction of the change.
function main()
    cases = audit_cases()
    runs = Vector{Vector{NamedTuple}}(undef,length(cases))

    # Each independent market has its own public feed and private random streams.
    Threads.@threads for i in eachindex(cases)
        runs[i] = examine(cases[i])
    end
    t = DataFrame(reduce(vcat,runs))
    @assert nrow(t)==12
    CSV.write(joinpath(OUT,"comparisons.csv"),t)
    println("All four restarts matched. Saved all ",nrow(t)," comparisons.")
end

# Launch only this diagnostic.
if abspath(PROGRAM_FILE)==@__FILE__
    main()
end
