# Repeat the supplementary comparisons under the same public news process as the main study.
include(joinpath(@__DIR__, "continuous-news.jl"))
include(joinpath(@__DIR__, "visible-sellers.jl"))
include(joinpath(@__DIR__, "repeat-order-memory.jl"))

# Each alternative describes the continuing investor's decision following an execution.
const CONTROL_POLICIES = merge(TIMING_POLICIES, (
    thirds=AfterFillPolicy(stay=1/3, neutral=1/3, reverse=1/3),
    stay_neutral=AfterFillPolicy(stay=2/3, neutral=1/3, reverse=0),
    stay_reverse=AfterFillPolicy(stay=2/3, neutral=0, reverse=1/3)))
const CONTROL_ROOT = joinpath(CONTINUOUS_ROOT, "supplement")

"""
    visiblehistory!(state, event, seed, graph, arm, seconds, last_trade, prior_close)

Record visible colors in the new markets for comparison with their own ordinary histories.

### Arguments
The weighted earnings path supplies a copy of the complete market and its public feed.

### Returns
The original social measurement columns for the two exchanges.

### Example
Pass visiblehistory! as the recovery segment for an ordinary training session.

### Throws
Checks in sellertape! require a fixed network and normal order timing.
"""
function visiblehistory!(state, event, seed, graph, arm, seconds, last_trade, prior_close)

    # The analysis checks this replay against the same market observed without a color tally.
    return sellertape!(state, event, seed, graph, arm, seconds, last_trade, prior_close; historical=false)
end

"""
    threehours!(state, event, seed, graph, arm, seconds, last_trade, prior_close; sampler=nothing)

Record the report and the first two hours of recovery, or just the part after a shared prefix.

### Arguments
The optional contact sampler starts after the report for order-size comparisons.

### Returns
Customer-side execution counts and minute prices.

### Example
Pass threehours! to weightedpath to record a fixed-neighbor policy screen.

### Throws
A short market history fails the range check.
"""
function threehours!(state, event, seed, graph, arm, seconds, last_trade, prior_close; sampler=nothing)

    # The last recorded close is 120 trading minutes after the earnings report.
    stop = NEWS_HOUR + 120 * 60
    @assert last(seconds) >= stop
    return weightedsegment!(state, event, seed, graph, arm, first(seconds):stop, last_trade, prior_close; sampler)
end

"""
    controlpaths(inputs, graph, seed, condition)

Reuse the original network, active customers, funding and random streams for each setup.

### Arguments
The condition selects a policy, order quantity, repeat-order schedule or forecasting sample.

### Returns
A table of simulated prices and executions, with a second table of visible colors where required.

### Example
Use `controlpaths(inputs, "grid", 48001, :reference)` for the one-share comparison.

### Throws
The two measurements of the reference path must agree at every minute.
"""
function controlpaths(inputs, graph, seed, condition)

    # Larger orders use the same two original endowment settings and dealer share budgets.
    policy = get(CONTROL_POLICIES, condition, ROUTED_AFTER_FILL)
    account = last(SIZE_CASES)

    # Increase only the order size in the first case and scale the customer endowment in the second.
    if condition in (:ten, :hundred)
        holdings = 10

        # Preserve the starting price when increasing the investor's cash and share endowment.
        if condition == :hundred
            holdings = 100
        end
        account = merge(account, (; order_size=10, shares=holdings, cash=100.0*holdings))
    end
    opening = continuousopening(inputs, seed, graph, policy, FACTS_SESSIONS; account)
    stop = DAY_TWO_CLOSE + 60 * FACTS_MINUTES
    ordinary = opening.state.readers.scores[DAY_TWO_CLOSE+1:stop]
    mixes = [inputs.mixes[s] for s in ordinary]
    outcomes = DataFrame[]
    observations = DataFrame[]

    # Both news conditions use identical starting accounts and the same underlying headlines.
    for arm in ("background", "background_earnings")
        scores = copy(ordinary)
        entry = copy(mixes)

        # Ordinary training needs one session without any earnings shock.
        if arm == "background_earnings"

            # Skip the second branch for the ordinary training sample.
            if condition == :common
                continue
            end

            # Use the same one-hour signal as the primary comparison.
            for t in 1:NEWS_HOUR
                pulse = panicfeed(FIGURE_WARM + t; duration=NEWS_HOUR)
                scores[t] = (1 - abs(pulse)) * ordinary[t] + pulse
                entry[t] = buildentrymix(merge(inputs.settings, (; lean=NEWS_BETA * scores[t])))
            end
        end
        args = (opening, opening.reader, seed, graph, (name=arm, entry=true, live=true), scores, entry, DIRECT_RESPONSE)

        # Use the original social forecasting samples and retain the public observations separately.
        if condition in (:common, :reference, :delay, :holdout)
            tape = weightedpath(args...; recovery_segment! = visiblehistory!)
            push!(observations, tape)

            # These cohorts enter the social forecasts only.
            if condition in (:common, :holdout)
                continue
            end
        end

        # Redraw contacts only after the report in the quantity and timing comparisons.
        if condition == :delay
            path = weightedpath(args...; observer_factory=colorsources, recovery_segment! = repeatsegment!)
        elseif condition in (:reference, :ten, :hundred)
            path = weightedpath(args...; observer_factory=colorsources, recovery_segment! = threehours!)
        else
            path = weightedpath(args...; recovery_segment! = threehours!)
            path.observers = fill("fixed", nrow(path))
        end

        # Verify that observing public colors never changes execution prices or counts.
        if condition in (:reference, :delay)
            fixed = path.observers .== "fixed"

            # The three delay schedules share the report prefix.
            if condition == :delay
                fixed .&= ismissing.(path.schedule) .| isequal.(path.schedule, "normal")
            end
            columns = [:minute, :price, :purchases, :sales]
            @assert path[fixed, columns] == last(observations)[1:180, columns]
        end
        push!(outcomes, path)
    end
    return outcomes, observations
end

"""
    controlstudy(smoke)

Regenerate all supplementary samples cited in the manuscript.

### Arguments
Set smoke to true for one seed per setup.

### Returns
Compressed records in the supplement directory.

### Example
Run `julia --startup-file=no --project=studies -t 9 studies/figures/continuous-controls.jl`.

### Throws
The original study thread limit and the verified initial history are required.
"""
function controlstudy(smoke)

    # Keep training, evaluation and the three original comparison samples separate.
    checkthreads()
    @assert isfile(joinpath(CONTINUOUS_ROOT, "replay-verified.txt"))
    jobs = Tuple{String,Int,Symbol}[]

    # Preserve the original forty ordinary sessions on each graph.
    for graph in RECOVERY_GRAPHS, seed in 1701:1740
        push!(jobs, (graph, seed, :common))
    end

    # Apply each policy throughout the history in this exploratory screen only.
    for offset in (48000, 49000), i in 1:40, condition in (keys(CONTROL_POLICIES)..., :ten, :hundred)
        push!(jobs, (RECOVERY_GRAPHS[mod1(i, 4)], offset+i, condition))
    end

    # The additional volume and order delay samples use their original network assignments.
    for (offset, n, name) in ((47000, 40, :holdout), (57000, 200, :delay))

        # Rotate through the same four assigned networks within each cohort.
        for i in 1:n
            push!(jobs, (RECOVERY_GRAPHS[mod1(i, 4)], offset+i, name))
        end
    end
    inputs = continuoussettings()
    visible = joinpath(CONTROL_ROOT, "visible")
    mkpath(visible)

    # Give the next available worker one trial at a time because the delay runs take longer.
    Threads.@threads :greedy for (graph, seed, name) in jobs

        # The short verification covers all output formats and all action policies.
        if smoke && (graph != "grid" || !(seed in (1701, 47001, 48001, 57001)))
            continue
        end
        folder = joinpath(CONTROL_ROOT, String(name))
        mkpath(folder)
        file = "$graph-$seed.csv.gz"
        target = joinpath(folder, file)
        social = joinpath(visible, file)
        need_social = name in (:common, :reference, :holdout, :delay)
        need_path = !(name in (:common, :holdout))

        # Resume only if all outputs needed for this market are available.
        if (!need_path || isfile(target)) && (!need_social || isfile(social))
            continue
        end
        paths, colors = controlpaths(inputs, graph, seed, name)

        # Each trial writes only its own paths and observed colors.
        for (destination, tables) in ((target, paths), (social, colors))

            # Some trials produce only an order history or only visible colors.
            if !isempty(tables)
                CSV.write(destination * ".tmp", vcat(tables...); compress=true)
                mv(destination * ".tmp", destination; force=true)
            end
        end
        println("Saved ", name, " ", graph, " ", seed)
        flush(stdout)
    end
end

# Run a validation subset or resume the entire supplementary comparison.
if abspath(PROGRAM_FILE) == @__FILE__
    @assert isempty(ARGS) || ARGS == ["smoke"]
    controlstudy(ARGS == ["smoke"])
end
