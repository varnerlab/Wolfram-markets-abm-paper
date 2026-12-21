# Follow the neutral and reverse markets of the depth experiment for two hours after the report.
# Writes policy-continuations.csv.gz, which Figure 2a and Supplementary Figure S1a use. Run
# julia --startup-file=no --project=studies -t 8 studies/figures/continue-prices.jl

# Use the paper's market, policy rules, news process and input checks.
include(joinpath(@__DIR__, "continuous-news.jl"))

# Carry each opening policy through the report and the following two hours.
function uninterrupted!(state, event, seed, graph, arm, seconds, last_trade, prior_close)

    # Start all three policies at the same opening, with fixed neighbors.
    @assert first(seconds) == 1 && last(seconds) >= 180 * 60
    paths = DataFrame[]
    for (key, policy) in pairs(TIMING_POLICIES)

        # Keep this branch's traders, orders, dealers and random streams across minute 60.
        market, feed = timingcopy(state, event, policy)
        name = String(key)
        report = timingsegment!(market, feed, seed, graph, arm, "report", name, "fixed",
                                last_trade, prior_close)
        recovery = timingsegment!(market, feed, seed, graph, arm, "recovery", name, "fixed",
                                  last(report.price), prior_close)
        push!(paths, report, recovery)
    end
    return vcat(paths...)
end

# Recreate both news conditions from a single opening and verify the recorded minutes.
function followprices(inputs, seed)

    # Match the network, investors and initial trade to the archived market.
    graph = RECOVERY_GRAPHS[mod1(seed, 4)]  # four graph types in the original seed order
    opening = continuousopening(inputs, seed, graph, TIMING_POLICIES.reference, FACTS_SESSIONS)
    directory = joinpath(CONTINUOUS_ROOT, "experiment", "wait-1")
    recorded = CSV.read(joinpath(directory, "$graph-$seed.csv.gz"), DataFrame; ntasks=1)
    @assert all(==(opening.last_trade), recorded.prior_close)

    # Construct the ordinary day before substituting the one-hour report in its paired copy.
    stop = DAY_TWO_CLOSE + 60 * FACTS_MINUTES  # last second of the trading day
    ordinary = opening.state.readers.scores[DAY_TWO_CLOSE+1:stop]
    paths = DataFrame[]
    for name in ("background", "background_earnings")

        # Keep the background news identical outside the report window.
        scores = copy(ordinary)
        mixes = [inputs.mixes[s] for s in ordinary]
        if name == "background_earnings"

            # Apply the original negative signal to the public score and entry distribution.
            for t in 1:NEWS_HOUR

                # Evaluate the report on the same second clock as the archived experiment.
                pulse = panicfeed(FIGURE_WARM + t; duration=NEWS_HOUR)
                scores[t] = (1 - abs(pulse)) * ordinary[t] + pulse
                mixes[t] = buildentrymix(merge(inputs.settings, (; lean=NEWS_BETA * scores[t])))
            end
            @assert minimum(scores) == -1 && scores[NEWS_HOUR:end] == ordinary[NEWS_HOUR:end]
        end

        # Follow each market without assigning a new policy when the report ends.
        arm = (; name, entry=true, live=true)
        path = weightedpath(opening, opening.reader, seed, graph, arm, scores, mixes, DIRECT_RESPONSE;
                            recovery_segment! = uninterrupted!)
        push!(paths, path)
    end

    # Check all report records and the full reference continuation against the original run.
    full = vcat(paths...)
    comparable(df) = (df.observers .== "fixed") .& ((df.phase .== "report") .| (df.policy .== "reference"))
    order = [:arm, :policy, :minute]
    @assert nrow(full) == 1080 && count(comparable(full)) == 600
    @assert sort(full[comparable(full), :], order) == sort(recorded[comparable(recorded), :], order)
    return select(full, :seed, :graph, :arm, :policy, :minute, :prior_close, :price)
end

# Store only the new continuations. The minute records of the experiment stay unchanged.
function extendprices()

    # Verify the input files and assign one result slot to each paired market.
    @assert bytes2hex(sha256(read(joinpath(CONTINUOUS_ROOT, "design.txt")))) == CONTINUOUS_DESIGN
    @assert bytes2hex(sha256(read(joinpath(TIMING_ROOT, "protocol.json")))) == TIMING_LOCK
    inputs = continuoussettings()
    seeds = 61001:61200
    paths = Vector{DataFrame}(undef, length(seeds))
    completed = Threads.Atomic{Int}(0)
    Threads.@threads :dynamic for i in eachindex(seeds)

        # Verify every overlap before accepting the extra two hours for this seed.
        paths[i] = followprices(inputs, seeds[i])
        done = Threads.atomic_add!(completed, 1) + 1  # include the current market
        if done == 1 || iszero(done % 20)

            # Report progress in batches so that long runs can be monitored.
            println("Checked ", done, " of ", length(seeds), " paired markets.")
            flush(stdout)
        end
    end

    # Save the two previously unobserved continuations for both news conditions.
    allpaths = reduce(vcat, paths)
    extra = allpaths[(allpaths.minute .> 60) .& (allpaths.policy .!= "reference"), :]
    @assert nrow(extra) == 200 * 2 * 2 * 120
    CSV.write(joinpath(CONTINUOUS_ROOT, "policy-continuations.csv.gz"), extra; compress=true)
end

# Run the extension only when invoked as a script.
if abspath(PROGRAM_FILE) == @__FILE__

    # Generate the data used in the combined price figure.
    extendprices()
end
