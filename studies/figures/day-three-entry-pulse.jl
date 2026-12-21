# Compare the historical panic feed with ordinary entry on the two routed exchanges.
include(joinpath(@__DIR__, "day-two-earnings.jl"))

# Retain the reference pulse and the full 10,000-second recovery window after the pulse.
const ENTRY_PULSE_LENGTH = FIGURE_PULSE_END - FIGURE_WARM
const ENTRY_FOLLOWUP = 10_000
const ENTRY_RESULT = joinpath(EARNINGS_DIR, "entry-pulse")

# Record the kinds of rules drawn by traders entering during the event.
struct EntryPulse
    active::Bool
    mixes::Vector{MyEntryMixModel}
    entrant_types::Vector{Int}
    prior_step::Int # absolute clock immediately before the first scheduled entry mix
end

"""
    EntryPulse(active, mixes, entrant_types)

Preserve the day-three start for existing earnings studies.

### Arguments
Supply the entry switch, scheduled distributions and counts of entrant types.

### Returns
A schedule beginning just after the second trading session.

### Example
Use `EntryPulse(true, mixes, zeros(Int, 3), 0)` to start at the first simulated second.

### Throws
The field constructor requires compatible types for the schedule and counts.
"""
function EntryPulse(active, mixes, entrant_types)

    # Preserve the time origin of historical day-three experiments.
    return EntryPulse(active, mixes, entrant_types, DAY_TWO_CLOSE)
end

# Set the rule distribution for new arrivals on both exchanges before the end-of-step replacements.
function (event::EntryPulse)(pilot, readers, t, ordinary)

    # A new resident's rule is available for inspection on the next second.
    second = t - event.prior_step

    # A trader born at the previous close is first visible on the following step.
    if 2 <= second <= length(event.mixes) + 1

        # Retain the original count across the two local populations.
        for market in pilot.markets

            # The historical classification follows the new trader's rule from the neutral rung.
            for seat in eachindex(market.born)

                # Count a birth once, before the trader can take its first step.
                if market.born[seat] == t - 1
                    event.entrant_types[2 + repeatend(market, seat)] += 1 # sell, neither, buy
                end
            end
        end
    end

    # The current score sets the distribution for replacements at the end of this step.
    if event.active && 1 <= second <= length(event.mixes)

        # Give each exchange the identical distribution before it draws any replacement policies.
        for market in pilot.markets
            setentrymix!(market, event.mixes[second])
        end
    end
    return (ordinary, nothing)
end

# Track the last trade, the public quote and the number of shares traders sold minus what they bought.
mutable struct EntryPulseTape
    rows::Vector{NamedTuple}
    net_sales::Int
end

# Sample on a common ten-second clock, including the exact end of the pulse.
function (tape::EntryPulseTape)(step, t, last_trade)

    # Begin at the day 2 close, with no day 3 trades yet.
    second = t - DAY_TWO_CLOSE
    if 0 <= second <= ENTRY_PULSE_LENGTH + ENTRY_FOLLOWUP

        # Each sale by a trader is a purchase by its executing dealer.
        if second > 0
            for fill in step.fills
                tape.net_sales -= fill.side
            end
        end

        # Save the last trade in this second, carrying it forward if there was no fill.
        if rem(second, 10) == 0
            push!(tape.rows, (; second, last_trade, midpoint=step.next_quotes.reference, tape.net_sales))
        end
    end
    return nothing
end

"""
    daythreeentrypulse()

Apply the saved panic experiment's entry rule at the day 3 open of each current two-exchange
market. Reproduce each control against its archived transactions and dealer inventories.

### Arguments
The study uses the saved liquidity calibration and its forty confirmation seeds.

### Returns
Writes paired trade prices, public quotes, net share sales and entrant rule counts.

### Example
Run `julia --project=studies -t 8 studies/figures/day-three-entry-pulse.jl` from the project root.

### Throws
A discrepancy in the original pulse settings or in the archived price history fails an assertion.
"""
function daythreeentrypulse()

    # Build the same entry distributions used in the reference simulation, including the neutral endpoint.
    reference = TOML.parsefile(joinpath(@__DIR__, "results", "panic-news-dealer-noise", "grid-11", "settings.toml"))
    settings = (; (Symbol(k) => v for (k,v) in reference["market"])...)
    @assert reference["beta"] == NEWS_BETA && reference["start"] == FIGURE_WARM
    @assert reference["neutral_again"] == FIGURE_PULSE_END && settings.lean == 0.0
    mixes = MyEntryMixModel[]
    for s in 1:ENTRY_PULSE_LENGTH

        # Translate the day 3 event clock to the original study's panic feed.
        lean = NEWS_BETA * panicfeed(FIGURE_WARM + s)
        push!(mixes, buildentrymix(merge(settings, (; lean))))
    end

    # Compare the two arms on the archived seeds and retain the original dealer noise and liquidity shocks.
    winner = first(CSV.read(joinpath(REFINE_DIR,"ranking.csv"), DataFrame))
    previous = CSV.read(joinpath(EARNINGS_DIR,"minutes.csv"), DataFrame)
    usual = previous[previous.arm .== "usual", :]
    columns = [:session,:minute,:last_trade,:shares_a,:shares_b,:net_aa,:net_ab,:net_ba,:net_bb]
    jobs = [(seed,active) for seed in REFINE_SEEDS for active in (false,true)]
    runs = Vector{NamedTuple}(undef,length(jobs))
    Threads.@threads :dynamic for i in eachindex(jobs)

        # Give each run its own population, random streams, trade records and count of entrants.
        seed, active = jobs[i]
        pulse = EntryPulse(active, mixes, zeros(Int,3))
        tape = EntryPulseTape(NamedTuple[], 0)
        result = routingexperiment(seed,true,true; depth=winner.depth * RESERVE_MULTIPLE, dealer_vol=DEALER_VOL,
            prepare_dealers! = postingrule(seed,winner.width,"common"), replay_news=false,
            report_moves! = pulse, observe_step! = tape)
        recorded = sort(usual[usual.seed .== seed,:], [:session,:minute])
        matched = 1:nrow(recorded)
        arm = "usual"

        # Price, dealer inventories and signed trade counts must match up to the news in each pulse run.
        if active
            matched = 1:(2 * FACTS_MINUTES)
            arm = "pulse"
        end
        @assert result.minutes[matched,columns] == recorded[matched,columns]
        out = DataFrame(tape.rows)
        @assert out.second == 0:10:(ENTRY_PULSE_LENGTH + ENTRY_FOLLOWUP)
        out.seed .= seed
        out.arm .= arm
        sell, neither, buy = pulse.entrant_types
        runs[i] = (; out, counts=(; seed, arm, sell, neither, buy))
        println("Verified ", seed, " ", arm)
        flush(stdout)
    end

    # Save paths without rounding so prices can be compared at any sampled event time.
    mkpath(ENTRY_RESULT)
    CSV.write(joinpath(ENTRY_RESULT,"paired-paths.csv"),reduce(vcat,[r.out for r in runs]))
    CSV.write(joinpath(ENTRY_RESULT,"entrants.csv"),DataFrame([r.counts for r in runs]))
end

# Run the comparison when this file is used as the study entry point.
if abspath(PROGRAM_FILE) == @__FILE__
    daythreeentrypulse()
end
