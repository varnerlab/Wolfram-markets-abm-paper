# Recover the final hour of ordinary prices for the 200 published market openings.
# Run julia --startup-file=no --project=studies -t 12 studies/figures/record-prior-prices.jl
# with the replication archive. The saved prior-prices.csv is enough to redraw the figures.
include(joinpath(@__DIR__, "continuous-news.jl"))

"""
    priorprices(inputs, opening)

Replay the shared history for one seed using the original reference policy and both
exchanges' public news. Return minute closes for the last trading hour only after
the two exposure records and final transaction match the archived opening.
"""
function priorprices(inputs, opening)

    # Use the same investor endowments, dealer reserves and random streams as continuousopening.
    seed, graph = opening.seed, String(opening.graph)
    account = merge(last(SIZE_CASES), (; after_fill=TIMING_POLICIES.reference))
    sessions = FACTS_SESSIONS
    state = size_pair(seed, account, merge(inputs.settings, (; kind=graph)), MyEntryMixModel[], inputs.width;
        news_sessions=sessions, initial_state_only=true)
    a, b = state.pilot.markets
    stop = DAY_TWO_CLOSE
    @assert a.steps == b.steps == 0 && stop == opening.seconds

    # The second population reads the same news with its own attention and interpretation draws.
    reader = newsreaders(20_000 + seed, :off, :variable; seats=length(b.born), sessions) # second reader's seed
    reader.scores = state.readers.scores
    reader.entrant_chance = state.readers.entrant_chance
    history = [inputs.mixes[reader.scores[t]] for t in 1:stop]
    entry = EntryPulse(true, history, zeros(Int, 3), 0)
    event = WeightedEarnings(entry, reader, DIRECT_RESPONSE, zeros(Int, 2), zeros(2),
        zeros(Int, 2), zeros(Int, 2), zeros(Int, 2))

    # Collect the two endpoints and the 59 intervening closes without drawing extra random numbers.
    price = dealerquotes(state.pilot).reference
    closes = Float64[]
    for t in 1:stop

        # Advance both exchanges by one second with the ordinary news score.
        step = size_step!(state, t, event; max_news_probability=event.max_probability)
        @assert a.entrymix === b.entrymix === history[t]

        # A second without an execution carries forward the last price.
        if !isempty(step.fills)

            # Select the last transaction in arrival order across the two dealers.
            price = last(step.fills).price
        end

        # Count backward from the common close because the simulation includes a warmup.
        remaining = stop - t
        if remaining <= 3600 && iszero(remaining % 60) # minute boundaries during the final hour

            # Store the trade price before applying any scaling.
            push!(closes, price)
        end
    end

    # Reject a replay if the price, response counts, exposures or contrarian counts differ.
    @assert length(closes) == 61 && last(closes) == opening.last_trade
    @assert event.eligible == [opening.eligible_a, opening.eligible_b]
    @assert event.expected == [opening.expected_a, opening.expected_b]
    @assert event.sells + event.buys == [opening.actions_a, opening.actions_b]
    @assert state.readers.residents == opening.contrarians_a && reader.residents == opening.contrarians_b

    # Minute −60 marks the close just before the report. Minute zero marks the report end.
    return DataFrame(; seed, graph, minute_from_report_end=-120:-60, price=closes)
end

# Keep the archived market data untouched and install only the verified price series.
function recordpriorprices()

    # Read all 200 opening audits in seed order.
    folder = joinpath(CONTINUOUS_ROOT, "experiment", "wait-1", "exposure")
    files = filter(f -> endswith(f, ".csv"), readdir(folder; join=true))
    openings = sort([only(CSV.File(f; stringtype=String)) for f in files]; by=r -> r.seed)
    @assert [r.seed for r in openings] == collect(61001:61200)
    inputs = continuoussettings()
    tables = Vector{DataFrame}(undef, length(openings))
    progress = Threads.Atomic{Int}(0)

    # The market streams depend on the seed, independently of the order of completion.
    Threads.@threads :dynamic for k in eachindex(openings)

        # Validate one opening before counting its series as complete.
        tables[k] = priorprices(inputs, openings[k])
        done = Threads.atomic_add!(progress, 1) + 1 # atomic_add! returns the previous count
        if done == 1 || iszero(done % 20)

            # Report batches of completed histories during the replay.
            println("Verified ", done, " of ", length(openings), " opening histories.")
            flush(stdout)
        end
    end

    # Write the source data for Figure 2 beside the experiment, leaving its records unchanged.
    target = joinpath(CONTINUOUS_ROOT, "prior-prices.csv")
    mkpath(dirname(target))
    CSV.write(target, reduce(vcat, tables))
end

# Run the recorder only when called as a script.
if abspath(PROGRAM_FILE) == @__FILE__

    # Produce the series used to display ordinary trading before the report.
    recordpriorprices()
end

