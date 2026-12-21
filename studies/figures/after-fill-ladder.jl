# Run the dealer-only pilot with julia -t 6 --project=studies studies/figures/after-fill-ladder.jl
include(joinpath(@__DIR__, "garch-calibration.jl"))

"""
    afterfillpilot(rule, seed; side = 48, secondcloses = nothing, flip_probability = nothing,
        limit_per_trader = nothing, arrival_order = true, audit = nothing, headlines = nothing,
        fill_trace = nothing)

Compare responses to a completed limit order on the five-color ladder. A continuing trader
returns to zero, steps one rung toward zero, or stays with probability one half and otherwise steps
one rung toward zero. Under the stay-or-switch rule, the trader stays at its end or jumps to
the opposite end. Each rule faces the same dealer noise for a given seed.

### Arguments
- `rule` is `:zero`, `:retreat`, `:stay_half`, or `:stay_or_flip`.
- `seed` sets the market, graph, dealer noise, and independent reset draws. The grid has `side^2` seats.
- `secondcloses` optionally receives each post-warmup dealer price, with one column per session.
- `flip_probability` is the chance of switching sides after a completed order under `:stay_or_flip`.
- `limit_per_trader` optionally replaces the pilot's dealer capacity per seat. The price limits still apply.
- `arrival_order` asks the dealer to visit eligible orders in their original submission order.
- `audit` optionally receives the post-warmup minute prices, inventories and cumulative order and shock totals.
- `headlines` optionally supplies the traders' responses to the current headline by calling `headlines(market, t)`.
- `fill_trace` optionally supplies a post-warmup range of seconds (`seconds`) and a seat-by-second
  matrix (`trades`). Each entry records a one-share purchase (+1), a sale (-1), or no fill (0).

### Returns
One row with within-session price statistics, dealer fills, and successive same-side fills by a trader.

### Example
`afterfillpilot(:retreat, 801)`

### Throws
An assertion fails if a fill violates dealer accounting or a continuing trader fills twice in a step.
"""
function afterfillpilot(rule, seed; side = 48, secondcloses = nothing, flip_probability = nothing,
    limit_per_trader = nothing, arrival_order = true, audit = nothing, headlines = nothing, fill_trace = nothing)
    @assert rule in (:zero, :retreat, :stay_half, :stay_or_flip)
    if rule == :stay_or_flip
        @assert flip_probability isa Real && 0 <= flip_probability <= 1
    else
        @assert flip_probability === nothing
    end
    config = TOML.parsefile(joinpath(@__DIR__, "results", "panic-news-dealer-noise", "grid-11", "settings.toml"))["market"]
    settings = merge((; (Symbol(k) => v for (k,v) in config)...), (; seed, graphseed=seed, side, depth=35.0))
    if limit_per_trader !== nothing
        settings = merge(settings, (; limit_per_trader))
    end
    market = buildmarket(settings)
    @assert market.fill isa LimitPriceFill && market.patience == 5 && market.reading isa ReadColors
    @assert market.number_of_colors == 5 && !any(market.pricesensitive) && settings.conformity == 0
    dealer_rng = Xoshiro(10_000 + seed)
    reset_rng = Xoshiro(300_000 + seed)
    sigma = 0.12 / sqrt(252 * 390 * 60)
    before = copy(market.holdings)
    lastside = zeros(Int, side^2)
    reset = zeros(Int, side^2)
    K = div(market.number_of_colors - 1, 2)
    closes = zeros(FACTS_MINUTES, FACTS_SESSIONS)

    # Check the dimensions of the optional record of completed trades.
    if fill_trace !== nothing

        # The first recorded second follows warmup and the last lies inside a measured session.
        @assert 1 <= first(fill_trace.seconds) <= last(fill_trace.seconds) <= 60 * length(closes)
        @assert Base.step(fill_trace.seconds) == 1
        @assert size(fill_trace.trades) == (side^2, length(fill_trace.seconds))
    end
    if secondcloses !== nothing
        @assert size(secondcloses) == (60 * FACTS_MINUTES, FACTS_SESSIONS)
    end
    fills = repeats = reversals = capped_seconds = 0
    cumulative_shock = 0.0
    cumulative_buys = cumulative_sells = cumulative_fills = 0

    for t in 1:(FACTS_PREFIX + 60 * length(closes))
        # The zero case uses the ordinary market call. All cases count fills in the same way.
        copyto!(before, market.holdings)
        shares = market.dealer.shares
        shock = sigma * randn(dealer_rng)
        market.dealer.cash *= exp(shock)
        moves = nothing
        if headlines !== nothing
            moves = headlines(market, t)
        end
        # Record departing traders' final holdings only during the requested seconds.
        elapsed = t - FACTS_PREFIX # seconds since the end of warmup
        departures = nothing
        if fill_trace !== nothing && elapsed in fill_trace.seconds

            # The departure log keeps the old trader's holdings before the replacement enters.
            departures = SocialGraphMarkets._leaverlog()
        end

        # Advance the same market under the chosen reset rule.
        if rule == :zero

            # The default reset returns the trader to the center of the ladder.
            step = step!(market, t; buys_first=!arrival_order, headline_moves=moves, leaverlog=departures)
        else

            # The supplied reset vector determines the next rung after each fill.
            step = step!(market, t; endreset=reset, buys_first=!arrival_order, headline_moves=moves, leaverlog=departures)
        end
        @assert step.matched == 0 && market.dealer.shares == shares - step.dealer
        @assert isfinite(step.price) && step.price > 0

        # Recover every completed trade from the change in the original trader's holdings.
        if departures !== nothing

            # Correct the seats already occupied by a new trader, then check both sides against dealer totals.
            column = elapsed - first(fill_trace.seconds) + 1 # the first captured second occupies column one
            changes = market.holdings .- before
            changes[departures.seat] .= departures.holdings .- before[departures.seat]
            @assert all(x -> -1 <= x <= 1, changes)
            @assert sum(abs, changes) == step.filled && sum(changes) == step.dealer
            fill_trace.trades[:, column] .= changes
        end

        # Record minute prices and running totals when the study requests an audit.
        if audit !== nothing
            cumulative_shock += shock
            cumulative_buys += step.buys
            cumulative_sells += step.sells
            cumulative_fills += step.filled
            if elapsed >= 0 && rem(elapsed, 60) == 0
                push!(audit, (; minute=div(elapsed,60), price=step.price, shares=market.dealer.shares,
                    trader_shares=sum(market.holdings), cumulative_shock, cumulative_buys, cumulative_sells,
                    cumulative_fills))
            end
        end

        # A continuing seat's one-share change is its completed trade. A replacement starts neutral.
        # The dealer counts the final fills of departing traders in volume; the repeat count covers continuing seats.
        continuing_fills = 0
        for i in eachindex(reset)
            reset[i] = 0
            if market.born[i] == t
                lastside[i] = 0
                continue
            end
            trade = market.holdings[i] - before[i]
            @assert abs(trade) <= 1
            if trade != 0
                continuing_fills += 1
                @assert market.colors[i] == trade * K && !market.waiting[i]
                if elapsed > 0 && lastside[i] == trade
                    repeats += 1
                elseif elapsed > 0 && lastside[i] == -trade
                    reversals += 1
                end
                if rule == :stay_or_flip
                    reset[i] = K
                    if rand(reset_rng) < flip_probability
                        reset[i] = -K
                    end
                elseif rule != :zero
                    reset[i] = K - 1
                    if rule == :stay_half && rand(reset_rng) < 0.5
                        reset[i] = K
                    end
                end
            end
            lastside[i] = trade
        end
        @assert continuing_fills <= step.filled <= continuing_fills + step.left
        if elapsed > 0
            fills += step.filled
            capped_seconds += step.filled == market.dealer.limit
            if secondcloses !== nothing
                secondcloses[elapsed] = step.price
            end
            if rem(elapsed, 60) == 0
                closes[div(elapsed, 60)] = step.price
            end
        end
    end
    rates = [growthrates(collect(session)) for session in eachcol(closes)]
    result = (; rule=String(rule), seed, seats=side^2, sessions=FACTS_SESSIONS,
        fills_per_minute=fills / length(closes), continuing_repeats_per_minute=repeats / length(closes),
        fitmoments(rates)...)
    if rule == :stay_or_flip
        return (; result..., flip_probability, dealer_limit=market.dealer.limit,
            continuing_reversals_per_minute=reversals / length(closes),
            fraction_at_dealer_limit=capped_seconds / (60 * length(closes)))
    end
    return result
end

if abspath(PROGRAM_FILE) == @__FILE__
    @assert isempty(ARGS) || ARGS == ["buys-first"]
    arrival = isempty(ARGS)
    filename = arrival ? "arrival-pilot-by-seed.csv" : "pilot-by-seed.csv"
    jobs = [(rule, seed) for seed in 801:806 for rule in (:zero, :retreat, :stay_half)]
    rows = Vector{NamedTuple}(undef, length(jobs))
    Threads.@threads :dynamic for i in eachindex(jobs)
        rows[i] = afterfillpilot(jobs[i]...; arrival_order=arrival)
        println("Finished ", jobs[i])
        flush(stdout)
    end
    folder = joinpath(@__DIR__, "results", "after-fill-ladder")
    mkpath(folder)
    CSV.write(joinpath(folder, filename), DataFrame(rows))
end
