# Use a single public news process for ordinary trading, the report and recovery.
if !isdefined(@__MODULE__, :TIMING_POLICIES)
    include(joinpath(@__DIR__, "policy-timing.jl"))
end

# Verify the study description and the market inputs before starting any simulation.
const CONTINUOUS_ROOT = TIMING_ROOT
const CONTINUOUS_DESIGN = "058ef1022d52939583410f91655f1dad4b44bd08da0610d1347464a2e01f07fd"
const CONTINUOUS_SETTINGS = "515279dd04ce303fc51781feead44e4dce44377384a75032b512425d7049d9a8"
const DIRECT_RESPONSE = 1 / 60 # maximum response probability per eligible second

"""
    continuoussettings()

Read the market settings and precompute entry policies for the two ordinary news intensities.

### Arguments
The settings file supplies the dealer reserve width and the common market parameters.

### Returns
The baseline, dealer reserve width and entry distributions indexed by signed news score.

### Example
Use `inputs = continuoussettings()` before starting the independent markets.

### Throws
The study requires the original, neutral distribution for the investors already present at time zero.
"""
function continuoussettings()

    # The only local color changes come from a policy, the public feed or an order outcome.
    path = joinpath(CONTINUOUS_ROOT, "settings.toml")
    @assert bytes2hex(sha256(read(path))) == CONTINUOUS_SETTINGS
    cfg = TOML.parsefile(path)
    settings = (; (Symbol(k) => v for (k, v) in cfg["market"])...)
    @assert iszero(settings.news) && iszero(settings.lean)
    @assert iszero(settings.pricesensitive) && settings.reading == "color"
    width = cfg["reserve_width"]

    # Each signed score supplies the same entry distribution to the two exchanges.
    mixes = Dict{Float64,MyEntryMixModel}()

    # Precompute one distribution for each sign at each intensity.
    for score in (-0.75, -0.01, 0.01, 0.75)
        mixes[score] = buildentrymix(merge(settings, (; lean=NEWS_BETA * score)))
    end
    return (; settings, width, mixes)
end

"""
    continuousopening(inputs, seed, graph, policy, sessions; account=last(SIZE_CASES))

Apply the ordinary trading rule on both exchanges throughout the initial history.

### Arguments
Supply the shared inputs, simulation seed, graph, post-fill policy and length of the news series.
The account specifies order quantity and investor endowments for the supplementary checks.

### Returns
The full opening state, second reader, last trade and separate exposure counts for each exchange.

### Example
Use `continuousopening(inputs, 48001, "grid", ROUTED_AFTER_FILL, 6)` for a reference market.

### Throws
Checks reject different public histories, shared response draws or missing reader updates.
"""
function continuousopening(inputs, seed, graph, policy, sessions; account=last(SIZE_CASES))

    # Initialize the funded seats before any news arrives, using the original graph and dealer streams.
    case = merge(account, (; after_fill=policy))
    @assert case.total_shares_per_dealer == 2000 && case.lot == 1
    state = size_pair(seed, case, merge(inputs.settings, (; kind=graph)), MyEntryMixModel[], inputs.width;
        news_sessions=sessions, initial_state_only=true)
    a, b = state.pilot.markets
    @assert a.steps == b.steps == 0 && iszero(a.news) && iszero(b.news)
    @assert all(iszero, a.born) && all(iszero, b.born)

    # Share the public data while drawing attention and contrarian assignments independently.
    reader = newsreaders(20_000 + seed, :off, :variable; seats=length(b.born), sessions)
    reader.scores = state.readers.scores
    reader.entrant_chance = state.readers.entrant_chance
    @assert reader.attention_rng != state.readers.attention_rng && reader.entry_rng != state.readers.entry_rng
    stop = DAY_TWO_CLOSE
    history = [inputs.mixes[reader.scores[t]] for t in 1:stop]
    entry = EntryPulse(true, history, zeros(Int, 3), 0) # the first policy mix applies at second one
    event = WeightedEarnings(entry, reader, DIRECT_RESPONSE, zeros(Int, 2), zeros(2),
        zeros(Int, 2), zeros(Int, 2), zeros(Int, 2))

    # Keep fill times with the two populations so that pending orders retain their history.
    last_fill = (zeros(Int, length(a.born)), zeros(Int, length(b.born))) # zero means no previous fill
    state = merge(state, (; last_fill))
    last_trade = dealerquotes(state.pilot).reference

    # Read the current headline before the broker handles each second of ordinary trading.
    for t in 1:stop
        step = size_step!(state, t, event; max_news_probability=event.max_probability)
        @assert a.entrymix === b.entrymix === history[t]

        # A departing investor's last trade does not belong to the new occupant of the seat.
        for trade in step.fills
            h, i = trade.home, trade.trader
            last_fill[h][i] = state.pilot.markets[h].born[i] == t ? 0 : t
        end

        # A minute without a trade retains the most recent transaction.
        if !isempty(step.fills)
            last_trade = last(step.fills).price
        end
    end
    @assert a.steps == b.steps == stop
    @assert all(event.eligible .> 0) && all(event.sells + event.buys .> 0)
    @assert reader.residents == count(reader.contrarians)
    @assert state.readers.residents == count(state.readers.contrarians)
    audit = (; seed, graph, seconds=stop, last_trade, eligible_a=event.eligible[1], eligible_b=event.eligible[2],
        expected_a=event.expected[1], expected_b=event.expected[2], actions_a=event.sells[1]+event.buys[1],
        actions_b=event.sells[2]+event.buys[2], contrarians_a=state.readers.residents, contrarians_b=reader.residents)
    return (; state, last_trade, reader, audit)
end

"""
    continuousmarket(inputs, graph, seed, name, group)

Generate either ordinary training records or a matched report and recovery comparison.

### Arguments
Supply the fixed inputs, graph, seed, policy name and output group.

### Returns
The ordinary history or the complete set of paired paths, together with the initial exposure counts.

### Example
Use `continuousmarket(inputs, "grid", 61001, :reference, "experiment")` for the first comparison.

### Throws
The paired experiment requires the reference policy at the opening and the same background after the report.
"""
function continuousmarket(inputs, graph, seed, name, group)

    # The original training samples used six sessions per policy and one for the common rate.
    sessions = 1
    total = FACTS_SESSIONS

    # The two complete initial sessions are additional to the six measured sessions.
    if group == "training"
        sessions = 6
        total = sessions + 2
    end
    opening = continuousopening(inputs, seed, graph, TIMING_POLICIES[name], total)
    stop = DAY_TWO_CLOSE + sessions * FACTS_MINUTES * 60 # absolute second of the final close
    ordinary = opening.state.readers.scores[DAY_TWO_CLOSE+1:stop]
    mixes = [inputs.mixes[s] for s in ordinary]
    arm = (name="background", entry=true, live=true)

    # Training records contain only ordinary trading under the assigned policy.
    if group in ("common", "training")
        table = weightedpath(opening, opening.reader, seed, graph, arm, ordinary, mixes, DIRECT_RESPONSE; sessions)
        @assert nrow(table) == sessions * FACTS_MINUTES && all(>(0), table.price)
        return table, opening.audit
    end

    # Interpolate the original one-hour report into the same signed background on both exchanges.
    @assert name == :reference
    scores = copy(ordinary)
    treatment = copy(mixes)

    # A negative pulse replaces a fraction of the ordinary score only during the report.
    for second in 1:NEWS_HOUR
        pulse = panicfeed(FIGURE_WARM + second; duration=NEWS_HOUR)
        score = (1 - abs(pulse)) * ordinary[second] + pulse
        scores[second] = score
        treatment[second] = buildentrymix(merge(inputs.settings, (; lean=NEWS_BETA * score)))
    end
    @assert minimum(scores) == -1 && scores[NEWS_HOUR:end] == ordinary[NEWS_HOUR:end]
    control = weightedpath(opening, opening.reader, seed, graph, arm, ordinary, mixes, DIRECT_RESPONSE;
        recovery_segment! = policybranches!)
    earnings = weightedpath(opening, opening.reader, seed, graph, merge(arm, (name="background_earnings",)),
        scores, treatment, DIRECT_RESPONSE; recovery_segment! = policybranches!)
    @assert nrow(control) == nrow(earnings) == 1080
    return vcat(control, earnings), opening.audit
end

"""
    continuousstudy(group)

Run the selected stage of the policy study.

### Arguments
Choose common, training, replay or experiment. The experiment uses the 200 seeds listed in the protocol.

### Returns
Writes complete minute records and the corresponding exposure audit in the study directory.

### Example
Run `julia --startup-file=no --project=studies -t 8 studies/figures/continuous-news.jl training`.

### Throws
A changed design, unknown group or missing verification for the paired run stops the calculation.
"""
function continuousstudy(group)

    # Check the study design and the fitted rates for every run.
    checkthreads()
    @assert bytes2hex(sha256(read(joinpath(CONTINUOUS_ROOT, "design.txt")))) == CONTINUOUS_DESIGN
    @assert bytes2hex(sha256(read(joinpath(TIMING_ROOT, "protocol.json")))) == TIMING_LOCK
    @assert group in ("common", "training", "replay", "experiment")
    jobs = Tuple{String,Int,Symbol}[]

    # Keep the forecast training and verification samples separate from the paired comparisons.
    if group == "common"

        # Each graph receives the same forty seed numbers for the common forecast.
        for graph in RECOVERY_GRAPHS, seed in 1701:1740
            push!(jobs, (graph, seed, :reference))
        end
    elseif group == "training"

        # Keep all three policies for each of the eighty training markets.
        for offset in (48000, 49000), i in 1:40, name in keys(TIMING_POLICIES)
            push!(jobs, (RECOVERY_GRAPHS[mod1(i, 4)], offset+i, name))
        end
    else
        ids = 48001:48004

        # Start the paired comparison only when both the news check and the forecast fit are complete.
        if group == "experiment"
            @assert isfile(joinpath(CONTINUOUS_ROOT, "replay-verified.txt"))
            ids = 61001:61200
        end

        # Keep each original graph assignment with its own simulation seed.
        for seed in ids
            push!(jobs, (RECOVERY_GRAPHS[mod1(seed, 4)], seed, :reference))
        end
    end
    inputs = continuoussettings()

    # Write the exposure counts before installing the completed price history.
    Threads.@threads :dynamic for (graph, seed, name) in jobs
        folder = joinpath(CONTINUOUS_ROOT, group, "wait-1")

        # Keep the three training histories of each seed separate.
        if group == "training"
            folder = joinpath(CONTINUOUS_ROOT, group, String(name))
        end
        mkpath(joinpath(folder, "exposure"))
        target = joinpath(folder, "$graph-$seed.csv.gz")
        counts = joinpath(folder, "exposure", "$graph-$seed.csv")

        # A complete trial may be reused after an interrupted run.
        if isfile(target) && isfile(counts)

            # Reject records from the earlier counter, which omitted repeats already in the queue.
            if group in ("replay", "experiment")
                @assert :inherited_repeated_fills in propertynames(CSV.File(target; limit=1, ntasks=1)) "Regenerate the old trial in a fresh directory."
            end
            continue
        end
        table, audit = continuousmarket(inputs, graph, seed, name, group)
        CSV.write(target * ".tmp", table; compress=true)
        CSV.write(counts, [audit])
        mv(target * ".tmp", target; force=true)
        println("Saved ", group, " ", name, " ", graph, " ", seed)
        flush(stdout)
    end
end

# The command line can run several groups in sequence with the same thread budget.
if abspath(PROGRAM_FILE) == @__FILE__

    # Process each requested stage in the order specified at the command line.
    for group in ARGS
        continuousstudy(group)
    end
end
