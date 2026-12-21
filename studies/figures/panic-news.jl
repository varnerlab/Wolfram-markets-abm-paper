# Append dealer-noise for the matched experiment with independent shocks to dealer cash.
# Run from the repository root: julia --project=studies studies/figures/panic-news.jl preferential 11
include(joinpath(@__DIR__, "figures-2-3.jl"))

# The archived open-market entry-shift experiment used one trading minute per step.
const NEWS_TRADING_MINUTES = 252 * 390
const NEWS_ANNUAL_DEALER_VOLATILITY = 0.4
const NEWS_PEAK = 400
const NEWS_BETA = 0.5
const NEWS_SNAPSHOTS = (200, 400, 600, 800, 1600)
const NEWS_RESULTS = joinpath(@__DIR__, "results", "panic-news")

"""
    panicfeed(t; duration = FIGURE_PULSE_END - FIGURE_WARM) -> Float64

Give the external news value applied to entrants at the end of step t. A single smooth pulse reaches
peak panic halfway between the last pre-pulse step and the return to neutral.

### Arguments
- `t`: the market step.
- `duration`: the number of updates from the onset to the return to neutral.

### Returns
- The feed on the scale from -1 (panic) to +1 (euphoria).

### Example
`panicfeed(400)`

### Throws
None.
"""
function panicfeed(t; duration=FIGURE_PULSE_END - FIGURE_WARM)::Float64

    # The news is neutral before the onset and from the end of the pulse onward.
    if t <= FIGURE_WARM || t >= FIGURE_WARM + duration
        return 0.0
    end

    # Reach the same peak panic halfway through every pulse.
    return -sinpi((t - FIGURE_WARM) / duration)^2
end

"""
    newsphase!(market, settings, laststep, pulse, masked, seats; dealer_shocks = nothing) -> Tuple

Advance one branch of the experiment. Change only the entry mix in the news treatment. In the
mechanism check, replace the previous displayed colors with a neutral reading before the next
decision. Traders still follow their own rules and their private news draws.

### Arguments
- `market`, `settings`: the shared starting market or a copy, and the settings used to draw rules.
- `laststep`, `pulse`, `masked`: final step, whether to apply the pulse, and whether to mask social input.
- `seats`: network seats to record over ten-step windows ending at each snapshot.
- `dealer_shocks`: optional log shocks to dealer cash, indexed by absolute step and applied before trading.

### Returns
- Step records and seat snapshots. Cohorts are assigned by the birth step of the trader making the trade.

### Example
`newsphase!(market, settings, 200, false, false, Int[])`

### Throws
An assertion fails if the identified trades disagree with the market clearing totals.
"""
function newsphase!(market, settings, laststep, pulse, masked, seats; dealer_shocks = nothing)::Tuple
    rows = NamedTuple[]
    maps = NamedTuple[]
    dealer_records = NamedTuple[]
    previous = similar(market.holdings)
    born = similar(market.born)
    trade = similar(market.holdings)
    windowbuys = zeros(Int, length(seats))
    windowsells = zeros(Int, length(seats))
    leavers = SocialGraphMarkets._leaverlog()
    colors = zeros(Int, settings.colors)
    for t in (market.steps + 1):laststep
        feed = 0.0
        if pulse && FIGURE_WARM < t <= FIGURE_PULSE_END
            feed = panicfeed(t)
            setentrymix!(market, buildentrymix(merge(settings, (lean = NEWS_BETA * feed,))))
        end
        if masked
            fill!(market.lastcolors, 0)
        end
        # Match the open-market dealer: an independent shock changes cash before orders are priced.
        if dealer_shocks !== nothing
            cash_before = market.dealer.cash
            market.dealer.cash *= exp(dealer_shocks[t])
            push!(dealer_records, (dealer_log_shock = dealer_shocks[t], price_before_trading = dealerprice(market.dealer),
                dealer_shares_before = market.dealer.shares, dealer_cash_added = market.dealer.cash - cash_before))
        end
        # Recover trades by the outgoing trader before the seat receives its replacement endowment.
        copyto!(previous, market.holdings)
        copyto!(born, market.born)
        for column in leavers
            empty!(column)
        end
        result = step!(market, t; leaverlog = leavers, colorcount = colors)
        trade .= market.holdings .- previous
        entrants = zeros(Int, 3)
        for (k, seat) in enumerate(leavers.seat)
            trade[seat] = leavers.holdings[k] - previous[seat]
            entrants[repeatend(market, seat) + 2] += 1
        end
        # Keep actual purchases and sales separate for incumbents, pulse-period entrants and later entrants.
        buys = zeros(Int, 3)
        sells = zeros(Int, 3)
        eligible = zeros(Int, 3)
        for i in eachindex(trade)
            cohort = 1
            if born[i] >= FIGURE_PULSE_END
                cohort = 3
            elseif born[i] > FIGURE_WARM
                cohort = 2
            end
            eligible[cohort] += 1
            if trade[i] > 0
                buys[cohort] += trade[i]
            elseif trade[i] < 0
                sells[cohort] -= trade[i]
            end
        end
        @assert sum(entrants) == result.left && maximum(abs, trade) <= 1
        @assert sum(buys) == result.matched + div(result.filled + result.dealer, 2)
        @assert sum(sells) == result.matched + div(result.filled - result.dealer, 2)
        push!(rows, (step = t, feed, entry_lean = NEWS_BETA * feed, entrants = result.left,
            entry_sell = entrants[1], entry_neither = entrants[2], entry_buy = entrants[3],
            price = result.price, new_buys = result.buys, new_sells = result.sells,
            matched = result.matched, dealer_net_sold = result.dealer, dealer_fills = result.filled,
            visible_sell_before_exit = first(colors), visible_buy_before_exit = last(colors),
            incumbent_seats = eligible[1], pulse_period_seats = eligible[2], later_seats = eligible[3],
            incumbent_buys = buys[1], incumbent_sells = sells[1], pulse_period_buys = buys[2],
            pulse_period_sells = sells[2], later_buys = buys[3], later_sells = sells[3]))
        # Seats and positions match Figure 2. The symbols give actual fills during the ten-step window.
        if !isempty(seats)
            for stamp in NEWS_SNAPSHOTS
                if stamp - 10 < t <= stamp
                    for (j, seat) in enumerate(seats)
                        windowbuys[j] += max(0, trade[seat])
                        windowsells[j] += max(0, -trade[seat])
                        if t == stamp
                            push!(maps, (step = t, seat, visible_color = market.lastcolors[seat],
                                buys = windowbuys[j], sells = windowsells[j]))
                        end
                    end
                    if t == stamp
                        fill!(windowbuys, 0)
                        fill!(windowsells, 0)
                    end
                end
            end
        end
    end
    data = DataFrame(rows)
    if dealer_shocks !== nothing
        data = hcat(data, DataFrame(dealer_records))
    end
    return data, DataFrame(maps)
end

"""
    newspair(graph, seed; dealer_noise = false) -> Nothing

Fork the same market at step 200 for a panic feed and its neutral control. Repeat both branches with
all social inputs held at neutral from step 201. File names identify the graph and the common seed.

### Arguments
- `graph`, `seed`: the graph type and the seed used for graph construction and market randomness.
- `dealer_noise`: enable the archived annual dealer volatility of 0.4 from the first step.

### Returns
- `nothing`. Saves per-step measurements, settings, and the selected market's network snapshots.

### Example
`newspair("preferential", 11)`

### Throws
An assertion fails if a neutral control disagrees with the archived experiment when available.
"""
function newspair(graph, seed; dealer_noise = false)::Nothing
    checkthreads()
    settings = merge(baselinesettings(), (side = 256, bins = 5, reading = "color", rounding = "away",
        fill = "limit", tolerance = 0.002, patience = 5, maxstep = 1, pricesensitive = 0.0,
        kind = graph, seed = seed, graphseed = seed, exit = "empty"))
    market = buildmarket(settings)
    root = NEWS_RESULTS
    shocks = nothing
    if dealer_noise
        root = joinpath(@__DIR__, "results", "panic-news-dealer-noise")
        # All four branches use identical dealer draws, independent of the traders and the external feed.
        rng = Xoshiro(seed + 10_000)
        shocks = zeros(FIGURE_END)
        sigma_step = NEWS_ANNUAL_DEALER_VOLATILITY / sqrt(NEWS_TRADING_MINUTES)
        for t in eachindex(shocks)
            shocks[t] = sigma_step * randn(rng)
        end
    end
    folder = joinpath(root, graph * "-" * string(seed))
    mkpath(folder)
    seats = Int[]
    if graph == "preferential" && seed == 11
        links = CSV.read(joinpath(@__DIR__, "results", "figure-2-network-links.csv"), DataFrame)
        seats = sort!(union(links.follower, links.followed))
        @assert length(seats) == 96
    end
    history, firstmap = newsphase!(market, settings, FIGURE_WARM, false, false, seats; dealer_shocks = shocks)
    for (pulse, name) in ((false, "neutral"), (true, "panic")), (masked, reading) in ((false, "visible"), (true, "masked"))
        sampled = seats
        if masked
            sampled = Int[]
        end
        tail, maps = newsphase!(deepcopy(market), settings, FIGURE_END, pulse, masked, sampled; dealer_shocks = shocks)
        data = vcat(history, tail)
        archive = joinpath(FIGURE_RAW, "figure2", graph, string(seed), "empty-1000-10", "steps.csv")
        if !dealer_noise && !pulse && !masked && isfile(archive)
            original = CSV.read(archive, DataFrame)
            @assert data.price == original.price && data.new_sells == original.sells && data.new_buys == original.buys
        end
        CSV.write(joinpath(folder, name * "-" * reading * ".csv"), data)
        if !isempty(sampled)
            CSV.write(joinpath(folder, name * "-network.csv"), vcat(firstmap, maps))
        end
        println(graph, " ", seed, " ", name, " ", reading)
        flush(stdout)
    end
    # Record the schedule with the exact settings used to build the starting market.
    io = open(joinpath(folder, "settings.toml"), "w")
    metadata = Dict{String, Any}("market" => tabledict(settings), "beta" => NEWS_BETA, "feed" => "negative squared sine",
        "start" => FIGURE_WARM, "peak" => NEWS_PEAK, "neutral_again" => FIGURE_PULSE_END, "last_step" => FIGURE_END,
        "snapshots" => collect(NEWS_SNAPSHOTS), "julia" => string(VERSION), "commit" => codecommit())
    if dealer_noise
        metadata["dealer_noise"] = Dict("annual_volatility" => NEWS_ANNUAL_DEALER_VOLATILITY,
            "steps_per_year" => NEWS_TRADING_MINUTES, "seed" => seed + 10_000,
            "timing" => "multiply dealer cash by exp(log shock) before each step, including warmup")
    end
    TOML.print(io, metadata)
    close(io)
    return nothing
end

if abspath(PROGRAM_FILE) == @__FILE__
    if !(length(ARGS) in (2, 3)) || (length(ARGS) == 3 && ARGS[3] != "dealer-noise")
        throw(ArgumentError("expected GRAPH SEED and optionally dealer-noise"))
    end
    newspair(ARGS[1], parse(Int, ARGS[2]); dealer_noise = length(ARGS) == 3)
end
