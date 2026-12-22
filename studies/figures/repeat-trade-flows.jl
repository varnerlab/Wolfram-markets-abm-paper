# Split purchases and sales into rapid repeats and other trades, and repeat the recovery without replacing
# investors who run out of cash or shares. Writes repeat-trade-flows.csv.gz. Run
# julia --startup-file=no --project=studies -t 10 studies/figures/repeat-trade-flows.jl

# Use the paper's market, policy rules, news process and input checks.
include(joinpath(@__DIR__, "continuous-news.jl"))
using SocialGraphMarkets: NoExit

const FLOW_FILE = joinpath(CONTINUOUS_ROOT, "repeat-trade-flows.csv.gz")

"""
    flowsegment!(state, news, seed, graph, arm, phase, name, minutes, last_trade, prior_close)

Advance one copied market over whole minutes and count its trades by direction and origin.

### Arguments
Use the copied market and news event, the labels of the path, the minutes to simulate, the last trade
before the segment and the prior close.

### Returns
One row per minute. A rapid repeat is a filled order that the investor submitted one second after
their previous trade. The repeat order columns count submissions, and the repeat purchase and sale
columns count filled orders. The column `replaced` counts the investors who left and were replaced.

### Example
Use phase "report" with minutes 1:60 and phase "recovery" with minutes 61:180.

### Throws
A market whose clock does not match the first minute fails an assertion.
"""
function flowsegment!(state, news, seed, graph, arm, phase, name, minutes, last_trade, prior_close)

    markets = state.pilot.markets
    @assert markets[1].steps == markets[2].steps == DAY_TWO_CLOSE + 60 * (first(minutes) - 1)
    recent = state.last_fill # second of each investor's last trade, zero if there was none
    submissions = (MyOrderModel[], MyOrderModel[]) # new orders of the current second on each exchange
    rows = NamedTuple[]

    for minute in minutes
        purchases = sales = repeat_purchases = repeat_sales = replaced = 0
        repeat_buy_orders = repeat_sell_orders = 0

        for second in 1:60
            t = DAY_TWO_CLOSE + 60 * (minute - 1) + second # absolute simulation clock
            empty!(submissions[1])
            empty!(submissions[2])
            step = size_step!(state, t, news; submissions, max_news_probability=news.max_probability)

            # Count the repeat orders submitted in this second, whether or not they fill later.
            for home in 1:2
                for order in submissions[home]
                    if recent[home][order.trader] == t - 1
                        repeat_buy_orders += Int(order.side > 0)
                        repeat_sell_orders += Int(order.side < 0)
                    end
                end
            end

            # Count each trade once, using the investor's previous trade to identify a rapid repeat.
            for trade in step.fills
                h, i = trade.home, trade.trader
                rapid = trade.submitted == recent[h][i] + 1
                last_trade = trade.price
                if trade.side > 0
                    purchases += 1
                    repeat_purchases += Int(rapid)
                else
                    sales += 1
                    repeat_sales += Int(rapid)
                end

                # The new occupant of a seat has no previous trade.
                if markets[h].born[i] == t
                    recent[h][i] = 0
                else
                    recent[h][i] = t
                end
            end

            # Every investor who entered in this second replaced one who left.
            for market in markets
                replaced += count(==(t), market.born)
            end
        end
        push!(rows, (; seed, graph, arm, phase, policy=name, minute, prior_close, price=last_trade,
            purchases, sales, repeat_purchases, repeat_sales, repeat_buy_orders, repeat_sell_orders, replaced))
    end
    return DataFrame(rows)
end

"""
    flowbranches!(state, event, seed, graph, arm, seconds, last_trade, prior_close)

Repeat the two experiments with fixed neighbors, then repeat the recovery without replacing investors.

### Arguments
The weightedpath function supplies one opening, one news condition, the clock and the price history.

### Returns
The rows of three report paths, three recovery paths and three recovery paths without replacement.

### Example
Pass flowbranches! as the recovery segment of weightedpath.

### Throws
An inconsistent clock fails an assertion.
"""
function flowbranches!(state, event, seed, graph, arm, seconds, last_trade, prior_close)

    @assert first(seconds) == 1 && last(seconds) >= 180 * 60
    paths = DataFrame[]

    # Trade under Stay or reverse until the report ends. Every recovery starts from this market.
    base, report = timingcopy(state, event, TIMING_POLICIES.reference)
    shared = flowsegment!(base, report, seed, graph, arm, "report", "reference", 1:60, last_trade, prior_close)
    push!(paths, shared)
    close = last(shared.price)

    for (key, policy) in pairs(TIMING_POLICIES)
        name = String(key)

        # The hour under Stay or reverse was already recorded.
        if key != :reference
            other, news = timingcopy(state, event, policy)
            push!(paths, flowsegment!(other, news, seed, graph, arm, "report", name, 1:60, last_trade, prior_close))
        end

        # Assign the policy when the report ends.
        market, news = timingcopy(base, report, policy)
        push!(paths, flowsegment!(market, news, seed, graph, arm, "recovery", name, 61:180, close, prior_close))

        # Start again from the same market, and keep every investor in place from the end of the report.
        closed, news = timingcopy(base, report, policy)
        for market in closed.pilot.markets
            market.exitrule = NoExit()
        end
        push!(paths, flowsegment!(closed, news, seed, graph, arm, "no_replacement", name, 61:180, close, prior_close))
    end
    return vcat(paths...)
end

"""
    followflows(inputs, seed)

Simulate one market with the report and with background news alone, and check it against the saved run.

### Arguments
Use the inputs from continuoussettings() and one of the 200 seeds of the experiment.

### Returns
The minute rows of both news conditions.

### Example
Use `followflows(continuoussettings(), 61001)` for the first market.

### Throws
A price, purchase, sale or rapid repeat that differs from the saved minute record fails an assertion.
"""
function followflows(inputs, seed)

    # Match the network, the investors and the prior close of the saved market.
    graph = RECOVERY_GRAPHS[mod1(seed, 4)] # four graph types in the original seed order
    opening = continuousopening(inputs, seed, graph, TIMING_POLICIES.reference, FACTS_SESSIONS)
    stop = DAY_TWO_CLOSE + 60 * FACTS_MINUTES # last second of the trading day
    ordinary = opening.state.readers.scores[DAY_TWO_CLOSE+1:stop]
    paths = DataFrame[]

    for name in ("background", "background_earnings")
        scores = copy(ordinary)
        mixes = [inputs.mixes[s] for s in ordinary]

        # Apply the report to the news score and to the policies of new investors.
        if name == "background_earnings"
            for t in 1:NEWS_HOUR
                pulse = panicfeed(FIGURE_WARM + t; duration=NEWS_HOUR)
                scores[t] = (1 - abs(pulse)) * ordinary[t] + pulse
                mixes[t] = buildentrymix(merge(inputs.settings, (; lean=NEWS_BETA * scores[t])))
            end
        end
        arm = (; name, entry=true, live=true)
        push!(paths, weightedpath(opening, opening.reader, seed, graph, arm, scores, mixes, DIRECT_RESPONSE;
            recovery_segment! = flowbranches!))
    end
    flows = vcat(paths...)

    # The report and recovery paths must repeat the saved experiment minute by minute.
    saved = CSV.read(joinpath(CONTINUOUS_ROOT, "experiment", "wait-1", "$graph-$seed.csv.gz"), DataFrame; ntasks=1)
    saved = sort(saved[saved.observers .== "fixed", :], [:arm, :phase, :policy, :minute])
    again = sort(flows[flows.phase .!= "no_replacement", :], [:arm, :phase, :policy, :minute])
    @assert nrow(saved) == nrow(again) == 1080
    for column in (:arm, :phase, :policy, :minute, :prior_close, :price, :purchases, :sales)
        @assert saved[!, column] == again[!, column] "seed $seed: $column differs from the saved run"
    end
    @assert saved.repeated_fills == again.repeat_purchases + again.repeat_sales
    @assert saved.repeats == again.repeat_buy_orders + again.repeat_sell_orders
    @assert all(iszero, flows.replaced[flows.phase .== "no_replacement"])
    return flows
end

"""
    writeflows(seeds)

Run the requested markets in parallel and save every minute once all checks pass.

### Arguments
Use 61001:61200 for the 200 markets of the experiment.

### Returns
Writes repeat-trade-flows.csv.gz for the full set of seeds. A shorter run only checks the markets.

### Example
Use `writeflows(61001:61004)` to check one market of each network type.

### Throws
A changed design or protocol file stops the run.
"""
function writeflows(seeds)

    checkthreads()
    @assert bytes2hex(sha256(read(joinpath(CONTINUOUS_ROOT, "design.txt")))) == CONTINUOUS_DESIGN
    @assert bytes2hex(sha256(read(joinpath(TIMING_ROOT, "protocol.json")))) == TIMING_LOCK
    inputs = continuoussettings()
    paths = Vector{DataFrame}(undef, length(seeds))
    Threads.@threads :dynamic for i in eachindex(seeds)
        paths[i] = followflows(inputs, seeds[i])
    end
    flows = reduce(vcat, paths)
    println("Checked ", length(seeds), " markets against the saved minute records.")

    # Save the file only for the complete experiment.
    if seeds == 61001:61200
        @assert nrow(flows) == 200 * 2 * (3 * 60 + 6 * 120)
        CSV.write(FLOW_FILE, flows; compress=true)
        println("Wrote ", FLOW_FILE)
    end
    return flows
end

# Run the 200 markets, or the first and last seed given on the command line.
if abspath(PROGRAM_FILE) == @__FILE__
    if length(ARGS) == 2
        writeflows(parse(Int, ARGS[1]):parse(Int, ARGS[2]))
    else
        writeflows(61001:61200)
    end
end
