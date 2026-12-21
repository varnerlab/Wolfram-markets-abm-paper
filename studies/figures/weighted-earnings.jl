# Let the earnings score influence entry policies and the decisions of both home populations.
include(joinpath(@__DIR__, "earnings-graph-recovery.jl"))

const WEIGHTED_ARMS = (
    (name="control", entry=false, live=false),
    (name="entry", entry=true, live=false),
    (name="live", entry=false, live=true),
    (name="both", entry=true, live=true))
const WEIGHTED_ROOT = joinpath(@__DIR__, "results", "weighted-earnings", "julia-$(VERSION)")

struct WeightedEarnings
    entry::EntryPulse
    second_reader::NewsReaders
    max_probability::Float64
    eligible::Vector{Int}
    expected::Vector{Float64}
    sells::Vector{Int}
    buys::Vector{Int}
    newcomer_moves::Vector{Int}
end

"""
    (event::WeightedEarnings)(pilot, first_reader, t, moves_a)

### Arguments
Use the common earnings score, both populations and the first venue's just-computed moves.

### Returns
A vector for each venue. A nonzero signal overrides the neighbor policy at an eligible
interior rung. New traders begin reading on the first decision after their arrival.
Record eligible decisions exposed to a nonzero score and responses by venue during the current minute.

### Example
Pass event to size_step! with the same maximum response probability.

### Throws
The reader rejects probabilities and scores outside their allowed ranges.
"""
function (event::WeightedEarnings)(pilot, first_reader, t, moves_a)

    # Assign the entry distribution before end-of-second replacements on both venues.
    event.entry(pilot, first_reader, t, moves_a)
    score = first_reader.scores[t]
    moves_b = event.second_reader(pilot.markets[2], t; score, max_probability=event.max_probability)
    moves = (moves_a, moves_b)

    # At zero intensity all decisions use the usual policy or the pending-order and reset rules.
    if iszero(score)
        return moves
    end

    # Count only eligible decisions, before order submission, settlement and replacement.
    for (venue, market) in pairs(pilot.markets)
        endpoint = div(market.number_of_colors - 1, 2)
        eligible = 0

        # A trader with an outstanding order or an end-rung reset cannot act on this signal.
        for seat in eachindex(market.born)

            # The router only applies these overrides to social traders free to update inside the ladder.
            if market.waiting[seat] || abs(market.colors[seat]) == endpoint || market.pricesensitive[seat]
                continue
            end
            eligible += 1
            move = moves[venue][seat]
            event.sells[venue] += Int(move < 0)
            event.buys[venue] += Int(move > 0)
            event.newcomer_moves[venue] += Int(move != 0 && market.born[seat] > DAY_TWO_CLOSE)
        end
        event.eligible[venue] += eligible
        event.expected[venue] += eligible * event.max_probability * abs(score)
    end
    return moves
end

"""
    weightedpath(opening, reader_b, seed, graph, arm, score, mixes, max_probability;
        sessions=1, observer_factory=nothing, recovery_segment! = weightedsegment!)

Run one news condition from the shared opening state.

### Arguments
Use the common opening state, venue B's reader types, the earnings series and corresponding
entry mixes. The treatment switches select entry and live reading independently.
Advance the market for the requested number of regular trading sessions. A custom segment
callback receives the full path with fixed peers, or each post-report path when peers vary.

### Returns
The default recorder returns minute closes, fills and live reaction counts. A custom recorder
defines the observations for the requested segment.

### Example
Use last(WEIGHTED_ARMS) to enable both effects of the report.

### Throws
An inconsistent two-venue configuration or response count fails its assertion.
"""
function weightedpath(opening, reader_b, seed, graph, arm, score, mixes, max_probability; sessions=1,
    observer_factory=nothing, recovery_segment! = weightedsegment!)

    # Give all cases the same opening balances, policies, queues, dealer shocks and interpretation types.
    state = deepcopy(opening.state)
    second_reader = deepcopy(reader_b)
    last_trade = opening.last_trade
    session_end = DAY_TWO_CLOSE + 60 * FACTS_MINUTES * sessions # seconds on the original trading clock
    live_feed = view(state.readers.scores, DAY_TWO_CLOSE+1:session_end)
    fill!(live_feed, 0.0)

    # An active reader uses the supplied signed series and sees a neutral score after its last entry.
    if arm.live
        live_feed[1:length(score)] .= score
    end

    # Disable the old additional random rung move for the entire test session in every case.
    for market in state.pilot.markets
        market.news = 0.0
        @assert !any(market.pricesensitive)
    end
    entry = EntryPulse(arm.entry, mixes, zeros(Int, 3))
    event = WeightedEarnings(entry, second_reader, max_probability, zeros(Int, 2),
        zeros(2), zeros(Int, 2), zeros(Int, 2), zeros(Int, 2))
    seconds = 1:length(live_feed)

    # With fixed neighbors the segment callback records the entire path, including the report.
    if observer_factory === nothing
        return recovery_segment!(state, event, seed, graph, arm.name, seconds, last_trade, opening.last_trade)
    end

    # Finish the report before copying the two dealers, all traders, pending orders and random streams.
    prefix = weightedsegment!(state, event, seed, graph, arm.name, 1:NEWS_HOUR, last_trade, opening.last_trade)
    copied_state, copied_event = deepcopy((state, event))
    sampler = observer_factory(copied_state, seed)
    remaining = NEWS_HOUR+1:last(seconds) # first decision after the release through the final close
    last_trade = last(prefix.price)
    fixed = recovery_segment!(state, event, seed, graph, arm.name, remaining, last_trade, opening.last_trade)
    sampled = recovery_segment!(copied_state, copied_event, seed, graph, arm.name, remaining, last_trade,
        opening.last_trade; sampler)

    # Leave measurements specific to the recovery experiment empty during the shared first hour.
    fixed_path = vcat(prefix, fixed; cols=:union)
    sampled_path = vcat(prefix, sampled; cols=:union)
    fixed_path.observers = fill("fixed", nrow(fixed_path))
    sampled_path.observers = fill("sampled", nrow(sampled_path))
    return vcat(fixed_path, sampled_path)
end

"""
    weightedsegment!(state, event, seed, graph, arm, seconds, last_trade, prior_close; sampler=nothing)

Advance an existing earnings branch over full minutes and retain its final market state.

### Arguments
The interval uses seconds since the opening fork. An optional sampler redraws each trader's
sources of visible colors on its home exchange before the normal color update.

### Returns
Minute prices and numbers of filled buy and sell orders on the original clock, with the common prior close.
Each order trades one share in the reference case.

### Example
Use `1:NEWS_HOUR` for the shared history within each news condition.

### Throws
An interval starting or ending inside a minute fails the completeness check.
"""
function weightedsegment!(state, event, seed, graph, arm, seconds, last_trade, prior_close; sampler=nothing,
    advance! = size_step!)

    # Segment boundaries coincide with the minute counter resets.
    @assert rem(first(seconds)-1, 60) == 0 && rem(last(seconds), 60) == 0
    rows = NamedTuple[]
    sales = purchases = 0

    # Keep both venues trading on the same clock across every measured session.
    for second in seconds

        # Redraw the source seats only in the alternative observer arrangement.
        if sampler !== nothing
            sampler(state.pilot.markets)
        end
        step = advance!(state, DAY_TWO_CLOSE + second, event; max_news_probability=event.max_probability)

        # A minute without a fill retains the most recent transaction price.
        for fill in step.fills
            last_trade = fill.price
            sales += Int(fill.side < 0)
            purchases += Int(fill.side > 0)
        end

        # Save interval counts rather than repeatedly counting the same response at later times.
        if rem(second, 60) == 0
            @assert all(event.newcomer_moves .<= event.sells + event.buys)
            @assert all(event.sells + event.buys .<= event.eligible)
            push!(rows, (; graph, seed, arm, minute=div(second, 60), prior_close,
                price=last_trade, purchases, sales, eligible=sum(event.eligible), expected=sum(event.expected),
                sell_moves=sum(event.sells), buy_moves=sum(event.buys), new_a=event.newcomer_moves[1],
                new_b=event.newcomer_moves[2], moves_a=event.sells[1]+event.buys[1], moves_b=event.sells[2]+event.buys[2]))
            sales = purchases = 0

            # Reset all counters for the next disjoint minute.
            for counter in (event.eligible, event.expected, event.sells, event.buys, event.newcomer_moves)
                fill!(counter, 0)
            end
        end
    end
    return DataFrame(rows)
end

"""
    weightedearnings(max_probability=1/60; background_check=false, sessions=1, news_sessions=FACTS_SESSIONS)

### Arguments
The maximum probability is the per-second chance of a live news decision at full intensity.
For a background comparison, sessions counts consecutive trading sessions starting at the release.
The news history must cover these sessions and the two sessions before the release.
Use the archived two-day warmup and four networks for each of forty seeds.
The optional background check compares a continuously fluctuating feed with the same
feed plus earnings, with both mechanisms enabled in each case.
An optional market case supplies the trader endowments, dealer inventory and order quantity
from initialization. A separate output directory identifies results from that case.

### Returns
Writes the four isolated cases, or the two background cases, under a probability-specific output directory.

### Example
Run julia --project=studies -t 8 studies/figures/weighted-earnings.jl. An optional numeric
argument changes the maximum attention probability. Add background for the continuous-feed pair.

### Throws
An invalid probability or mismatch with an archived opening price stops the calculation.
"""
function weightedearnings(max_probability=1/60; background_check=false, mean_wait_seconds=1,
    cadence_output=nothing, markets=nothing, sessions::Int=1, observer_factory=nothing,
    recovery_segment! = weightedsegment!, market_case=nothing, news_sessions::Int=FACTS_SESSIONS)

    # Prepare the common one-hour bad-news score and the historical policy distribution at each second.
    checkthreads()
    if !(0 <= max_probability <= 1)
        throw(ArgumentError("maximum response probability must be in [0,1]"))
    end
    output = joinpath(WEIGHTED_ROOT, "pmax-$max_probability")

    # Two sessions precede the report in the pre-generated news history.
    if !(1 <= sessions <= news_sessions - 2) || (sessions > 1 && !background_check)
        throw(ArgumentError("the requested horizon must fit the background news history after day two"))
    end

    # Give each choice of background a separate archive.
    if background_check
        output = joinpath(output, "background-check")
    end

    # Keep the submission experiment separate from the reference price paths.
    if cadence_output !== nothing
        output = joinpath(cadence_output, "wait-$mean_wait_seconds")
    elseif mean_wait_seconds != 1
        throw(ArgumentError("a submission-delay run needs a separate results directory"))
    end

    # Store longer paths separately so a one-session archive cannot satisfy a longer replay.
    if sessions > 1
        output = joinpath(output, "sessions-$sessions")
    end

    # Keep four-arm observer experiments out of the two-arm reference archive.
    if observer_factory !== nothing
        @assert background_check
        output = joinpath(output, "neighbor-sampling")
    end
    mkpath(output)
    cfg = TOML.parsefile(joinpath(@__DIR__, "results", "panic-news-dealer-noise", "grid-11", "settings.toml"))
    settings = (; (Symbol(k) => v for (k,v) in cfg["market"])...)
    case = only(c for c in SIZE_CASES if c.name == "2000-shares-per-dealer")

    # A distinct experiment directory holds replays with different endowments or order sizes.
    if market_case !== nothing
        @assert cadence_output !== nothing
        case = market_case
    end
    width = first(CSV.read(joinpath(REFINE_DIR, "ranking.csv"), DataFrame)).width
    score = [panicfeed(FIGURE_WARM+s; duration=NEWS_HOUR) for s in 1:NEWS_HOUR]
    mixes = [buildentrymix(merge(settings, (; lean=NEWS_BETA * s))) for s in score]
    @assert minimum(score) == -1 && last(score) == settings.lean == 0
    jobs = [(graph, seed) for seed in RECOVERY_SEEDS for graph in RECOVERY_GRAPHS]

    # A prespecified subset can balance the four networks across independent seeds.
    if markets !== nothing
        jobs = markets
    end

    # Reuse the policy mixes for each possible background score across all markets and traders.
    plain_mixes = Dict{Float64,MyEntryMixModel}()
    combined_mixes = Dict{Float64,Vector{MyEntryMixModel}}()

    # Only the robustness comparison needs a table of mixtures with background headlines.
    if background_check

        # The archived background switches sign independently at either of two intensity levels.
        for b in (-0.75, -0.01, 0.01, 0.75)
            plain_mixes[b] = buildentrymix(merge(settings, (; lean=NEWS_BETA * b)))
            combined = (1 .- abs.(score)) .* b .+ score # smooth transition to the report at peak intensity
            combined_mixes[b] = [buildentrymix(merge(settings, (; lean=NEWS_BETA * value))) for value in combined]
        end
    end

    # Rebuild each market once before forking the four day-three experiments.
    Threads.@threads :dynamic for (graph, seed) in jobs
        filename = "$graph-$seed.csv"
        target = joinpath(output, filename * ".gz")

        # Resume cadence runs only from files installed after both matched paths completed.
        if cadence_output !== nothing && isfile(target)
            continue
        end
        opening = size_pair(seed, case, merge(settings, (; kind=graph)), MyEntryMixModel[], width;
            return_open_state=true, mean_wait_seconds, news_sessions)

        # The original one-second clock must reproduce archived openings when available.
        if market_case === nothing && mean_wait_seconds == 1 && seed in RECOVERY_SEEDS
            archive = CSV.read(joinpath(RECOVERY_OUTPUT, filename), DataFrame)
            @assert opening.last_trade == only(archive.price[(archive.arm .== "shared") .& (archive.second .== 0)])
        end
        venue_b = opening.state.pilot.markets[2]
        reader_b = newsreaders(20_000 + seed, :off, :variable; seats=length(venue_b.born), sessions=news_sessions)
        reader_b.entrant_chance .= opening.state.readers.entrant_chance
        birth_rng = Xoshiro(820_000 + seed)

        # A already tracks reader identities. Assign B's opening traders from the same birth-date law.
        for seat in eachindex(venue_b.born)
            first_decision = max(1, venue_b.born[seat] + 1) # new seats first act one second after arrival
            reader_b.contrarians[seat] = rand(birth_rng) < reader_b.entrant_chance[first_decision]
        end
        reader_b.residents = count(reader_b.contrarians)
        paths = DataFrame[]

        # In the continuous-feed check both cases have active news readers and news-sensitive entry.
        if background_check
            stop = DAY_TWO_CLOSE + 60 * FACTS_MINUTES * sessions # full news history used by both branches
            background = opening.state.readers.scores[DAY_TWO_CLOSE+1:stop]
            combined = copy(background)
            baseline_mixes = [plain_mixes[b] for b in background]
            earnings_mixes = copy(baseline_mixes)

            # Outside the report hour both arms receive exactly the same news and entry distributions.
            for second in eachindex(score)
                b = background[second]
                combined[second] = (1 - abs(score[second])) * b + score[second]
                earnings_mixes[second] = combined_mixes[b][second]
            end
            @assert minimum(combined) == -1 && maximum(abs, combined) <= 1
            @assert combined[NEWS_HOUR:end] == background[NEWS_HOUR:end]
            push!(paths, weightedpath(opening, reader_b, seed, graph,
                (; name="background", entry=true, live=true), background, baseline_mixes, max_probability;
                sessions, observer_factory, recovery_segment!))
            push!(paths, weightedpath(opening, reader_b, seed, graph,
                (; name="background_earnings", entry=true, live=true), combined, earnings_mixes, max_probability;
                sessions, observer_factory, recovery_segment!))
        else

            # Isolate the entry and live response channels when the report is the only news.
            for arm in WEIGHTED_ARMS
                path = weightedpath(opening, reader_b, seed, graph, arm, score, mixes, max_probability)
                push!(paths, path)
            end
        end

        # With attention disabled, enabling the live channel must reproduce each matching treatment.
        if !background_check && seed == first(RECOVERY_SEEDS)

            # Check transaction prices and both executed share counts at every minute with neutral or tilted entry.
            for (reference, live) in ((1, 3), (2, 4))
                zero = weightedpath(opening, reader_b, seed, graph, WEIGHTED_ARMS[live], score, mixes, 0.0)
                @assert zero.price == paths[reference].price && zero.sales == paths[reference].sales
                @assert zero.purchases == paths[reference].purchases && all(iszero, zero.buy_moves + zero.sell_moves)
            end
        end
        CSV.write(target * ".tmp", vcat(paths...); compress=true)
        mv(target * ".tmp", target; force=true)

        # Display completed pairs so a long cadence run can be monitored or resumed.
        if cadence_output !== nothing
            println("Saved ", mean_wait_seconds, "s ", graph, " ", seed)
            flush(stdout)
        end
    end
    println("Verified and saved ", length(jobs), " matched markets in ", output)
end

# Choose the per-eligible-second attention probability from the command line.
if abspath(PROGRAM_FILE) == @__FILE__

    # Enable the matched background comparison independently of the selected attention probability.
    background_check = "background" in ARGS
    arguments = filter(!=("background"), ARGS)
    probability = 1/60

    # An explicit probability overrides the one-in-sixty default.
    if !isempty(arguments)
        probability = parse(Float64, only(arguments))
    end
    weightedearnings(probability; background_check)
end
