# Test the proposed trade size and the earlier dealer depth on the same day 3 entry pulse.
include(joinpath(@__DIR__, "day-three-entry-pulse.jl"))

# All dollar amounts are actual cash. In the router, one order transfers one whole lot at a price per lot.
const SIZE_CASES = (
    (name="current", lot=1, shares=10, cash=1000.0, depth=2800),
    (name="ten_share_orders", lot=10, shares=100, cash=10000.0, depth=2800),
    (name="previous_depth", lot=1, shares=10, cash=1000.0, depth=5),
    (name="ten_share_orders_original_cash", lot=10, shares=100, cash=1000.0, depth=2800),
    (name="2000-shares-per-dealer", lot=1, shares=10, cash=1000.0, total_shares_per_dealer=2000))
const SIZE_DIR = joinpath(ENTRY_RESULT, "order-size")
const SIZE_CHECKPOINTS = (400, 1400, 5400, 10400)

# Draw ordinary news and dealer shocks in the same order as the six-day routing experiment.
function size_step!(state, t, pulse; withdraw_half=false, submissions=(nothing, nothing), max_news_probability=1.0,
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
    return routingstep!(state.pilot,t; cross_venue=true, headline_moves=headlines,
        a_submissions=submissions[1], b_submissions=submissions[2], submission_clock=get(state, :submission_clock, nothing),
        observe_decisions)
end

# Advance one matched pair from a common initial history, including its outstanding limit orders.
function size_pair(seed, case, settings, mixes, width; checkpoints=SIZE_CHECKPOINTS, pre_news_seconds=0,
    record_fills! = nothing, return_news_state=false, return_open_state=false, mean_wait_seconds=1,
    news_sessions=FACTS_SESSIONS, initial_state_only=false)

    # Keep the dollar price per share and the dealers' initial physical shares per trader explicit.
    lot = case.lot
    @assert rem(case.shares,lot) == 0
    nominal_depth = 0.0
    initial_dealer_shares = 0.0
    if hasproperty(case, :total_shares_per_dealer)

        # The literal share budget covers both the live pool and the dealer's reserve.
        initial_dealer_shares = case.total_shares_per_dealer
        nominal_depth = initial_dealer_shares / (ROUTING_SIDE^2 * RESERVE_MULTIPLE)
    else

        # Earlier calibrated cases specify the typical posted shares per home trader.
        nominal_depth = case.depth
        initial_dealer_shares = nominal_depth * ROUTING_SIDE^2 * RESERVE_MULTIPLE
    end

    # The market builder takes total dealer inventory in lots per home trader.
    base = merge(settings,(; side=ROUTING_SIDE, price=settings.price*lot, holdings=div(case.shares,lot),
        cash=case.cash, depth=initial_dealer_shares/(ROUTING_SIDE^2 * lot), limit_per_trader=1.0))
    a = buildmarket(merge(base,(; seed, graphseed=seed)))
    b = buildmarket(merge(base,(; seed=20_000+seed, graphseed=20_000+seed)))
    @assert all(==(case.shares), lot .* a.holdings) && all(==(case.cash),a.cash)
    @assert lot * a.dealer.shares == lot * b.dealer.shares == initial_dealer_shares
    @assert a.dealer.cash == b.dealer.cash == initial_dealer_shares * settings.price
    
    # Apply the assigned submission interval from the first warmup second through the measured session.
    clock = nothing
    if mean_wait_seconds != 1
        clock = SubmissionClock(mean_wait_seconds, seed, (length(a.cash), length(b.cash)))
    end
    state = (; pilot=TwoExchangePilot(a,b; seed=30_000+seed, order_size=get(case, :order_size, 1),
            after_fill=get(case, :after_fill, ROUTED_AFTER_FILL)),
        submission_clock=clock,
        readers=newsreaders(seed,:bursts,:variable; seats=ROUTING_SIDE^2, sessions=news_sessions),
        prepare! = postingrule(seed,width,"common"), shocks=(Xoshiro(40_000+seed),Xoshiro(50_000+seed)),
        sigma=DEALER_VOL / sqrt(252*FACTS_MINUTES*60))

    # Let the continuous news experiment apply the same reading rule starting at second one.
    if initial_state_only
        return state
    end

    # Optionally record the shared market history before the earnings and control branches split.
    history = NamedTuple[]
    last_trade = dealerquotes(state.pilot).reference
    for t in 1:DAY_TWO_CLOSE

        # Preserve the last transaction if both dealers fail to execute any order in this second.
        step = size_step!(state,t,nothing)
        if !isempty(step.fills)
            last_trade = last(step.fills).price
        end

        # Sample the final part of day two on the same ten-second clock as the event paths.
        second = t - DAY_TWO_CLOSE # negative until the final day-two trade observation
        if record_fills! !== nothing && -pre_news_seconds < second <= 0
            record_fills!("shared", second, step.fills, lot)
        end
        if pre_news_seconds > 0 && second >= -pre_news_seconds && rem(second, 10) == 0
            push!(history, (; seed, second, price=last_trade/lot))
        end
    end

    # Release experiments fork every treatment from this exact market and trade price.
    if return_open_state
        return (; state, last_trade)
    end

    # Count the physical shares in both dealers' quoting pools at the day 2 close.
    opening_depth = lot * (a.dealer.shares+b.dealer.shares) / (2 * ROUTING_SIDE^2)
    observations = NamedTuple[]
    traces = NamedTuple[]
    for active in (false,true)

        # Copy all queues, dealer reserves, news reader types and random streams together.
        branch = deepcopy(state)
        pulse = EntryPulse(active,mixes,zeros(Int,3))
        price = last_trade
        fills = net_sales = idle = 0
        arm = "usual"
        if active
            arm = "pulse"
        end
        for s in 1:maximum(checkpoints)

            # Record real shares separately from the number of executed block orders.
            step = size_step!(branch,DAY_TWO_CLOSE+s,pulse)
            if record_fills! !== nothing
                record_fills!(arm, s, step.fills, lot)
            end
            fills += length(step.fills)
            if isempty(step.fills)
                idle += 1
            else
                price = last(step.fills).price
            end
            for f in step.fills
                net_sales -= lot * f.quantity * f.side
            end

            # Keep a short price history for checking the entire decline and recovery.
            if rem(s,10) == 0
                push!(traces,(; seed, setting=case.name, arm, second=s, price=price/lot,
                    net_sales, day2_close=last_trade/lot))
            end

            # Compare the same elapsed seconds across order sizes, including the exact end of the pulse.
            if s in checkpoints
                push!(observations,(; seed, setting=case.name, arm, lot, birth_shares=case.shares,
                    birth_cash=case.cash, nominal_depth, initial_dealer_shares, opening_depth, day2_close=last_trade/lot,
                    opening_shares_a=lot*a.dealer.shares, opening_shares_b=lot*b.dealer.shares,
                    second=s, price=price/lot, net_sales, fills, idle_seconds=idle))
            end
        end

        # Provide a fully advanced news branch for experiments that perturb the live market.
        if active && return_news_state
            return (; observations, traces, history, news_state=branch)
        end
    end
    return (; observations,traces,history)
end

"""
    testordersizes(scenarios, seeds)

Compare fixed block sizes and dealer inventory in the day 3 entrant experiment.

### Arguments
`scenarios` contains the order sizes and balances. Each seed supplies the same random streams
in every scenario, with a common day 2 state for its pulse and control runs.

### Returns
Writes paired prices per share and actual shares traded separately for each scenario.

### Example
Run `julia --project=studies -t 8 studies/figures/earnings-order-size.jl`.

### Throws
The current one-share scenario must reproduce the saved event paths and net sales.
"""
function testordersizes(scenarios, seeds)

    # The two venues use the original entrant shock and the current dealer posting schedule.
    config = TOML.parsefile(joinpath(@__DIR__,"results","panic-news-dealer-noise","grid-11","settings.toml"))
    settings = (; (Symbol(k)=>v for (k,v) in config["market"])...)
    mixes = [buildentrymix(merge(settings,(; lean=NEWS_BETA*panicfeed(FIGURE_WARM+s))))
        for s in 1:ENTRY_PULSE_LENGTH]
    winner = first(CSV.read(joinpath(REFINE_DIR,"ranking.csv"),DataFrame))
    @assert winner.depth == first(SIZE_CASES).depth && settings.depth == SIZE_CASES[3].depth
    archive = CSV.read(joinpath(ENTRY_RESULT,"paired-paths.csv"),DataFrame)
    mkpath(SIZE_DIR)
    for case in scenarios

        # Run both branches of each seed on one thread and keep the results in seed order.
        runs = Vector{NamedTuple}(undef,length(seeds))
        Threads.@threads :dynamic for i in eachindex(seeds)
            runs[i] = size_pair(seeds[i],case,settings,mixes,winner.width)
            println("Finished ",case.name," ",seeds[i])
            flush(stdout)
        end
        rows = DataFrame(reduce(vcat,[r.observations for r in runs]))
        trace = DataFrame(reduce(vcat,[r.traces for r in runs]))

        # An exact baseline replay validates prices, event time, reserve copies and order counting.
        if case.name == "current"
            saved = subset(archive,:seed=>ByRow(in(seeds)),:second=>ByRow(>(0)))
            keys = [:seed,:arm,:second]
            sort!(saved,keys)
            sort!(trace,keys)
            @assert trace[:,keys] == saved[:,keys]
            @assert trace.price == saved.last_trade && trace.net_sales == saved.net_sales
        end
        CSV.write(joinpath(SIZE_DIR,case.name*"-checkpoints.csv"),rows)
        CSV.write(joinpath(SIZE_DIR,case.name*"-paths.csv"),trace)
    end
end

# A single named case can be run independently, with an optional seed count for a short diagnostic.
if abspath(PROGRAM_FILE) == @__FILE__
    cases = collect(SIZE_CASES)
    seeds = collect(REFINE_SEEDS)
    if !isempty(ARGS)
        cases = filter(c -> c.name == ARGS[1],cases)
        @assert !isempty(cases)
    end
    if length(ARGS) == 2
        seeds = seeds[1:parse(Int,ARGS[2])]
    end
    testordersizes(cases,seeds)
end
