# Run the full comparison with julia --project=studies -t 8 studies/figures/two-exchange-experiment.jl
include(joinpath(@__DIR__, "news-readers.jl"))

# Use new seeds and keep the group sizes, dealer settings and public quote rule fixed across conditions.
const ROUTING_SEEDS = 1001:1012
const ROUTING_SIDE = 16
const ROUTING_RESULTS = joinpath(@__DIR__, "results", "two-exchange-routing")

# Compare opposite one-second headlines in copies of the same market after the dealer shocks.
function replayheadlines(pilot, t, readers, rng, cross_venue)

    # The same people attend to both headlines, with the same interpretation and 75 percent attention.
    positive = zeros(Int8, length(readers.moves))
    for i in eachindex(positive)

        # A contrarian reads a positive headline as a reason to move toward selling.
        if rand(rng) < 0.75
            positive[i] = readers.contrarians[i] ? -1 : 1
        end
    end

    # Copy the same pre-trade prices, resting orders, colors, and all market random streams twice.
    outcomes = map((positive, -positive)) do moves

        # Record B's exact new orders, its inventory and its own price in each replay.
        branch = deepcopy(pilot)
        submissions = MyOrderModel[]
        step = routingstep!(branch, t; cross_venue, headline_moves=(moves,nothing), b_submissions=submissions)
        b = branch.markets[2].dealer
        net_a_at_b = sum((f.side for f in step.fills if f.home == 1 && f.venue == 2); init=0)
        return (; submissions, price_b=dealerprice(b), shares_b=b.shares, net_a_at_b)
    end

    # B's seats, sides, limits and order priority must agree before either dealer executes a trade.
    up, down = outcomes
    @assert up.submissions == down.submissions
    original_price = dealerprice(pilot.markets[2].dealer)
    price_diff_bp = 10_000 * (up.price_b - down.price_b) / original_price
    inventory_diff = up.shares_b - down.shares_b
    net_diff = up.net_a_at_b - down.net_a_at_b

    # A home-only dealer cannot receive A's orders in this second.
    if !cross_venue
        @assert iszero(price_diff_bp) && iszero(inventory_diff) && iszero(net_diff)
    end
    return (; readers_contrarian=readers.residents, seats=length(positive),
        b_new_orders=length(up.submissions), price_diff_bp, inventory_diff, a_net_at_b_diff=net_diff)
end

# Simulate one complete six-session path, carrying queues, prices and populations across session boundaries.
function routingexperiment(seed, cross_venue, news_on; depth=35.0, dealer_vol=0.12,
    prepare_dealers! = nothing, replay_news=news_on, report_moves! = nothing, observe_step! = nothing)

    # Start the two populations from separate draws using the established five-color market settings.
    config = TOML.parsefile(joinpath(@__DIR__, "results", "panic-news-dealer-noise", "grid-11", "settings.toml"))["market"]
    settings = merge((; (Symbol(k) => v for (k,v) in config)...),
        (; side=ROUTING_SIDE, depth, limit_per_trader=1.0))
    a, b = map((seed, 20_000 + seed)) do local_seed

        # Each group has its own grid and resident rules.
        buildmarket(merge(settings, (; seed=local_seed, graphseed=local_seed)))
    end
    pilot = TwoExchangePilot(a,b; seed=30_000 + seed)
    readers = newsreaders(seed, :bursts, :variable; seats=length(a.cash))
    shocks = (Xoshiro(40_000 + seed), Xoshiro(50_000 + seed))
    replay_rng = Xoshiro(60_000 + seed)
    sigma = dealer_vol / sqrt(252 * FACTS_MINUTES * 60) # annual dealer noise converted to a one-second scale
    meta = (; seed, routing=cross_venue ? "automatic" : "home", news=news_on ? "A" : "off")

    # A fill count and a net purchase count identify both the submitting group and the executing dealer.
    volume = zeros(Int, 2, 2)
    net = zeros(Int, 2, 2)
    minutes = NamedTuple[]
    replays = NamedTuple[]
    loud_seconds = crossed_seconds = stale_seconds = 0
    news_sum = 0.0
    last_trade = dealerquotes(pilot).reference

    # Warm up the market, then observe every second of six consecutive 390-minute sessions.
    for t in eachindex(readers.scores)

        # Independent dealer shocks are identical across all four conditions for this seed.
        for (market,rng) in zip(pilot.markets,shocks)
            market.dealer.cash *= exp(sigma * randn(rng))
        end

        # A liquidity experiment can reallocate each dealer's own reserves before orders arrive.
        if prepare_dealers! !== nothing
            prepare_dealers!(pilot, t)
        end
        moves = readers(a,t)
        elapsed = t - FACTS_PREFIX # first measured second has elapsed time one

        # In the two news runs replay one prescheduled second every half hour, away from minute boundaries.
        if replay_news && elapsed > 0 && mod(elapsed,1800) == 30
            replay = replayheadlines(pilot, t, readers, replay_rng, cross_venue)
            push!(replays, (; meta..., elapsed, replay...))
        end

        # Give A its usual news and let a scheduled public report reach both populations.
        opening_shares = (a.dealer.shares, b.dealer.shares)
        response = news_on ? moves : nothing
        headline_moves = (response, nothing)
        if report_moves! !== nothing

            # Each population supplies its own traders' responses to the same public announcement.
            headline_moves = report_moves!(pilot, readers, t, response)
        end
        step = routingstep!(pilot, t; cross_venue, headline_moves)

        # Retain the most recent transaction for the consolidated minute close.
        if !isempty(step.fills)
            last_trade = last(step.fills).price
        end

        # A study can record an opening transaction inside the first measured minute.
        if observe_step! !== nothing
            observe_step!(step, t, last_trade)
        end

        # Count signed purchases at each dealer and verify every single share of both inventories.
        net_a = net_b = 0
        for f in step.fills

            # The executing dealer sells one share on a positive fill and buys one on a negative fill.
            if f.venue == 1
                net_a += f.side
            else
                net_b += f.side
            end

            # Exclude warmup trades from all reported volumes.
            if elapsed > 0
                volume[f.home,f.venue] += 1
                net[f.home,f.venue] += f.side
            end
        end
        @assert a.dealer.shares == opening_shares[1] - net_a
        @assert b.dealer.shares == opening_shares[2] - net_b

        # Collect trade and quote diagnostics only inside the observation window.
        if elapsed > 0
            score = news_on ? readers.scores[t] : 0.0
            news_sum += score
            loud_seconds += abs(score) == 0.75
            crossed_seconds += step.next_quotes.bid > step.next_quotes.ask
            stale_seconds += isempty(step.fills)

            # Store minute closes, dealer inventories, routed volume, and signed trader purchases.
            if rem(elapsed,60) == 0
                index = div(elapsed,60) # count the observed minutes from one
                session = cld(index,FACTS_MINUTES)
                minute = mod1(index,FACTS_MINUTES)
                push!(minutes, (; meta..., session, minute, price_a=dealerprice(a.dealer),
                    price_b=dealerprice(b.dealer), last_trade, bid=step.next_quotes.bid,
                    ask=step.next_quotes.ask, shares_a=a.dealer.shares, shares_b=b.dealer.shares,
                    fills_aa=volume[1,1], fills_ab=volume[1,2], fills_ba=volume[2,1], fills_bb=volume[2,2],
                    net_aa=net[1,1], net_ab=net[1,2], net_ba=net[2,1], net_bb=net[2,2],
                    loud_seconds, news_sum, crossed_seconds, no_fill_seconds=stale_seconds,
                    contrarian_share_a=readers.minute_share[index]))
                fill!(volume, 0)
                fill!(net, 0)
                loud_seconds = crossed_seconds = stale_seconds = 0
                news_sum = 0.0
            end
        end
    end

    # Check that each condition covers the same observation window and the specified replay schedule.
    @assert length(minutes) == FACTS_MINUTES * FACTS_SESSIONS
    @assert length(replays) == (replay_news ? div(FACTS_MINUTES * FACTS_SESSIONS,30) : 0)
    return (; minutes=DataFrame(minutes), replays=DataFrame(replays))
end

# Run the four conditions for each independent seed and save the unrounded observations in time order.
if abspath(PROGRAM_FILE) == @__FILE__

    # Keep results in a fixed order regardless of which thread finishes each run first.
    jobs = [(seed, auto, news) for seed in ROUTING_SEEDS for auto in (false,true) for news in (false,true)]
    runs = Vector{NamedTuple}(undef,length(jobs))
    Threads.@threads :dynamic for i in eachindex(jobs)

        # A run owns its two markets and every random stream it uses.
        runs[i] = routingexperiment(jobs[i]...)
        println("Finished ", jobs[i])
        flush(stdout)
    end

    # The replay table contains only the two conditions in which A reads external news.
    mkpath(ROUTING_RESULTS)
    CSV.write(joinpath(ROUTING_RESULTS, "minutes.csv"), reduce(vcat, [r.minutes for r in runs]))
    CSV.write(joinpath(ROUTING_RESULTS, "headline-replays.csv"),
        reduce(vcat, [r.replays for r in runs if !isempty(r.replays)]))
end
