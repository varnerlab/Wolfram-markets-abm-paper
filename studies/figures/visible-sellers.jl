# Replay the fixed-neighbor markets and count links to publicly visible sell colors.

# The continuous-news comparison already loaded this market implementation.
if !isdefined(@__MODULE__, :WeightedEarnings)
    include(joinpath(@__DIR__, "weighted-earnings.jl"))
end

const VISIBLE_SELLERS = joinpath(@__DIR__, "results", "visible-sellers", "julia-$(VERSION)", "seconds")
const SELLER_REFERENCE = joinpath(@__DIR__, "results", "observer-recovery", "julia-$(VERSION)")

"""
    followercounts(market)

Count incoming observation links once for a fixed social graph.

### Arguments
The market supplies one list of followed seats per observer on its home exchange.

### Returns
One integer per seat, including zero for seats without followers.

### Example
Use `followercounts(state.pilot.markets[1])` before the first recorded step.

### Throws
A market that exposes intentions instead of colors fails the reading check.
"""
function followercounts(market)

    # Count one link for each follower, regardless of the attention weight on that link.
    @assert market.reading isa ReadColors
    followers = zeros(Int, length(market.lastcolors))

    # Each observer supplies the list of traders whose public colors it can read.
    for followed in market.graph.followed

        # A trader can appear in several observers' lists.
        for seat in followed
            followers[seat] += 1
        end
    end
    @assert sum(followers) == sum(length, market.graph.followed)
    return followers
end

"""
    visiblecounts(markets, followers)

Count sell-colored seats and the observation links pointing to them across both exchanges.

### Arguments
Use the post-replacement colors and fixed incoming link counts for each exchange.

### Returns
The number of seats showing the sell endpoint and their combined number of followers.

### Example
Use `visiblecounts(state.pilot.markets, counts)` at the end of a trading second.

### Throws
Mismatched seat and follower arrays fail the length check.
"""
function visiblecounts(markets, followers)

    # Count only the public colors that will be available during the next second.
    sellers = links = 0
    @assert length(markets) == length(followers)

    # A venue's color ladder determines its sell endpoint.
    for (market, incoming) in zip(markets, followers)
        endpoint = -div(market.number_of_colors - 1, 2) # lowest ladder rung
        @assert length(market.lastcolors) == length(incoming)

        # Each seat counts once in the population and once per follower in the network.
        for i in eachindex(incoming)

            # An exiting trader has already been replaced by a neutral entrant.
            if market.lastcolors[i] == endpoint
                sellers += 1
                links += incoming[i]
            end
        end
    end
    return sellers, links
end

"""
    sellerreference(graph, seed, arm, minutes)

Read the matching archived minute series for a fixed graph and normal order timing.

### Arguments
Use the graph name, market seed, news condition and required number of trading minutes.

### Returns
The original minute closes and executed customer purchases and sales.

### Example
Use `sellerreference("grid", 1701, "background", 390)` for an ordinary training path.

### Throws
Missing files, wrong identifiers or incomplete minute sequences stop the replay.
"""
function sellerreference(graph, seed, arm, minutes)

    # Select the corresponding archive before comparing any outcomes.
    if seed in RECOVERY_SEEDS
        folder = joinpath(WEIGHTED_ROOT, "pmax-$(1/60)", "background-check")
    elseif 47001 <= seed <= 47040
        folder = joinpath(@__DIR__, "results", "submission-delay", "julia-$(VERSION)", "confirm", "wait-1")
    elseif seed >= 57001
        folder = joinpath(SELLER_REFERENCE, "repeat-order-memory", "experiment", "wait-1", "neighbor-sampling")
    else
        base = SELLER_REFERENCE

        # The second set of forty markets was archived separately.
        if seed >= 49001
            base = joinpath(base, "replication")
        end
        folder = joinpath(base, "wait-1", "sessions-3", "neighbor-sampling")
    end
    archive = CSV.read(joinpath(folder, "$graph-$seed.csv.gz"), DataFrame)
    @assert all(==(seed), archive.seed) && all(==(graph), archive.graph)
    keep = (archive.arm .== arm) .& (archive.minute .<= minutes)

    # Only the two later studies also recorded time-varying neighbors.
    if seed >= 48001
        keep .&= archive.observers .== "fixed"
    end

    # The timing experiment has one shared first hour and three subsequent schedules.
    if seed >= 57001
        keep .&= ismissing.(archive.schedule) .| (coalesce.(archive.schedule, "") .== "normal")
    end
    reference = archive[keep, :]
    @assert reference.minute == 1:minutes
    return reference
end

"""
    sellertape!(state, event, seed, graph, arm, seconds, last_trade, prior_close)

Record public sell colors without changing the simulator or consuming random draws.

### Arguments
Use the matched earnings driver with its original state, event, seed, graph and news arm.
The starting price is the last trade before the report. The time range starts at the open.

### Returns
Minute closes, recent customer purchases and sales, and public sell and link counts at the close
and over each minute.

### Example
Pass `sellertape!` as the segment callback to `weightedearnings`.

### Throws
The historical replay stops at the first disagreement with the archived prices or executions.
Use historical=false for the separately checked continuous news histories.
"""
function sellertape!(state, event, seed, graph, arm, seconds, last_trade, prior_close; historical=true)

    # Retain the full ordinary session wherever it was archived and two hours of recovery.
    minutes = 180

    # All archives before the repeat-order experiment saved the complete ordinary session.
    if seed < 57001 && arm == "background"
        minutes = FACTS_MINUTES
    end
    @assert first(seconds) == 1 && last(seconds) >= 60 * minutes
    @assert state.pilot.order_size == 1 && state.pilot.after_fill == ROUTED_AFTER_FILL
    @assert state.submission_clock === nothing
    reference = nothing

    # Historical replays compare to the original initialization. Corrected runs use their own controls.
    if historical
        reference = sellerreference(graph, seed, arm, minutes)
        @assert all(==(prior_close), reference.prior_close)
    end

    # Fixed seat identities preserve incoming links through population turnover.
    markets = state.pilot.markets
    followers = (followercounts(markets[1]), followercounts(markets[2]))
    seats = length(followers[1]) + length(followers[2])
    links = sum(followers[1]) + sum(followers[2])
    @assert seats > 0 && links > 0
    rows = NamedTuple[]
    buys_by_second = zeros(Int, 60)
    sales_by_second = zeros(Int, 60)

    # Record each minute separately to match the saved trade history.
    for minute in 1:minutes

        # Start new public color counts at the beginning of each trading minute.
        sellers = sell_links = seat_seconds = link_seconds = 0

        # Include all sixty observations in the within-minute average.
        for s in 1:60

            # Run the original dealer-only step using the same news and order streams.
            t = DAY_TWO_CLOSE + 60 * (minute - 1) + s # absolute simulation second
            step = size_step!(state, t, event; max_news_probability=event.max_probability)

            # Replace the previous minute's observations at this second.
            buys_by_second[s] = sales_by_second[s] = 0

            # A one-share dealer fill contributes to exactly one customer-side count.
            for trade in step.fills
                last_trade = trade.price
                buys_by_second[s] += Int(trade.side > 0)
                sales_by_second[s] += Int(trade.side < 0)
            end

            # The last iteration supplies the snapshot at the exact minute close.
            sellers, sell_links = visiblecounts(markets, followers)
            seat_seconds += sellers
            link_seconds += sell_links
        end

        # Require identical closing prices and both sides of volume before retaining observations.
        purchases = sum(buys_by_second)
        sales = sum(sales_by_second)

        # A corrected history has different opening balances and its own minute checks.
        if historical
            @assert last_trade == reference.price[minute]
            @assert purchases == reference.purchases[minute] && sales == reference.sales[minute]
        end

        # Give the trade-only forecast the same time resolution as the visible colors.
        push!(rows, (; graph, seed, arm, minute, prior_close, price=last_trade, purchases, sales,
            seats, links, sellers, sell_links, seat_seconds, link_seconds,
            buys_1=buys_by_second[60], sales_1=sales_by_second[60],
            buys_5=sum(@view buys_by_second[56:60]), sales_5=sum(@view sales_by_second[56:60]), # last 5 seconds
            buys_15=sum(@view buys_by_second[46:60]), sales_15=sum(@view sales_by_second[46:60]), # last 15 seconds
            buys_30=sum(@view buys_by_second[31:60]), sales_30=sum(@view sales_by_second[31:60]))) # last 30 seconds
    end
    @assert followers == (followercounts(markets[1]), followercounts(markets[2]))
    return DataFrame(rows)
end

# Interleave the four network types in every cohort and resume only from completed matches.
if abspath(PROGRAM_FILE) == @__FILE__
    jobs = Tuple{String,Int}[]

    # Use the original forty ordinary histories on each graph to fit the transition models.
    for graph in RECOVERY_GRAPHS

        # The same forty training seeds were used on every graph type.
        for seed in RECOVERY_SEEDS

            # A short replay checks one training path for each network.
            if isempty(ARGS) || ARGS == ["training"] || (ARGS == ["smoke"] && seed == first(RECOVERY_SEEDS))
                push!(jobs, (graph, seed))
            end
        end
    end

    # The archive starting at 47001 checks the five-minute forecast chosen on the other samples.
    for (start, count) in ((48001, 40), (49001, 40), (57001, 200), (47001, 40))

        # The smoke check uses the first matching market on each graph from each archive.
        for i in 0:(count - 1)

            # Keep the smoke records for the full comparison after exact replay succeeds.
            if isempty(ARGS) || (ARGS == ["smoke"] && i < 4)
                push!(jobs, (RECOVERY_GRAPHS[mod1(i+1, 4)], start+i)) # cycle through the four graph types
            end
        end
    end
    @assert !isempty(jobs)
    weightedearnings(; background_check=true, markets=jobs, cadence_output=VISIBLE_SELLERS,
        recovery_segment! = sellertape!)
end
