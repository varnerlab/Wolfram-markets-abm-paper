# Build the source tables of Figures 1–4, Supplementary Figure S1 and the forecast and volume
# tables from the analysis outputs. Run analyze-policy-timing.jl and mode-uncertainty.jl first.
# Writes figs/data/Fig1*, Fig2*, Fig3*, Fig4* and FigS1* tables in the Julia output folder.
# Figure 5 has its own script, stylized-facts.jl, because it also reads the SPY minute bars.
include(joinpath(@__DIR__, "PaperCommon.jl"))
include(joinpath(@__DIR__, "GrowthFacts.jl"))
include(joinpath(@__DIR__, "ModeFits.jl"))

# The hour before the report, rebuilt from the simulation seeds by record-prior-prices.jl.
const PRIOR_PRICES = joinpath(STUDY_DIR, "prior-prices.csv")
# Neutral and reverse markets that keep their policy from the start of the report, by continue-prices.jl.
const CONTINUATIONS = joinpath(STUDY_DIR, "policy-continuations.csv.gz")
const PERCENTILES = (0.05, 0.25, 0.50, 0.75, 0.95)
const PERCENTILE_NAMES = (:p05, :p25, :median, :p75, :p95)

datafile(name) = joinpath(FIGURE_DATA_DIR, name)

"""
    bysegment(frame, phase, policy, observers)

Rows of a table for one phase, policy and neighbor arrangement.
"""
function bysegment(frame::DataFrame, phase, policy, observers)
    rows = (frame.phase .== phase) .& (frame.policy .== policy) .& (frame.observers .== observers)
    return frame[rows, :]
end

"""
    pricearrays(markets, paths, ends, curves) -> Dict

Arrange the scaled prices as `data[(phase, policy, observers)][name]`, a markets × minutes matrix
for `name` in "ordinary", "earnings" and "gap", and check them against the saved curves and endpoints.
"""
function pricearrays(markets::DataFrame, paths::DataFrame, ends::DataFrame, curves::DataFrame)

    @assert length(unique(paths.seed)) == 200 && nrow(paths) == 200 * 6 * 180
    @assert isapprox(paths.earnings .- paths.ordinary, paths.gap; atol=1e-10)
    position = Dict(seed => i for (i, seed) in enumerate(markets.seed))
    data = Dict{Tuple{String,String,String},Dict{String,Matrix{Float64}}}()
    for (phase, minutes) in (("report", 60), ("recovery", 120))
        for policy in POLICIES
            for observers in OBSERVERS
                rows = bysegment(paths, phase, policy, observers)
                arrays = Dict{String,Matrix{Float64}}()
                for name in ("ordinary", "earnings", "gap")
                    m = fill(NaN, 200, minutes)
                    for r in eachrow(rows)
                        m[position[r.seed], r.minute] = r[name]
                    end
                    @assert all(isfinite, m)

                    # Each minute's mean and percentiles equal the saved curve.
                    curve = sort(bysegment(curves, phase, policy, observers), :minute)
                    @assert isapprox(vec(mean(m; dims=1)), curve[!, name*"_mean"]; atol=1e-9)
                    for (p, suffix) in ((0.1, "_p10"), (0.5, "_median"), (0.9, "_p90"))
                        @assert isapprox([quantile(m[:, j], p) for j in 1:minutes], curve[!, name*suffix]; atol=1e-9)
                    end
                    arrays[name] = m
                end

                # The last gap and the worst gap equal the saved market outcomes.
                outcome = bysegment(ends, phase, policy, observers)
                @assert outcome.seed == markets.seed
                @assert isapprox(arrays["gap"][:, end], outcome.gap_end; atol=1e-9)
                if phase == "report"
                    @assert isapprox(vec(minimum(arrays["gap"]; dims=2)), outcome.worst_gap; atol=1e-9)
                end
                data[(phase, policy, observers)] = arrays
            end
        end
    end
    return data
end

"""
    priorprices(markets, ends) -> Matrix{Float64}

Prices in the hour before the report, minutes −120 to −60, scaled so the close at −60 is 100.
"""
function priorprices(markets::DataFrame, ends::DataFrame)

    earlier = readtable(PRIOR_PRICES)
    position = Dict(seed => i for (i, seed) in enumerate(markets.seed))
    before = fill(NaN, 200, 61)
    for r in eachrow(earlier)
        before[position[r.seed], r.minute_from_report_end+121] = r.price
    end
    @assert all(isfinite, before)

    # The close at minute −60 is the prior close of both markets in the pair.
    prior = bysegment(ends, "report", "reference", "fixed").prior_close
    @assert isapprox(before[:, end], prior; atol=1e-12, rtol=1e-14)
    scaled = 100 .* (before ./ before[:, end])
    @assert all(scaled[:, end] .== 100)
    return scaled
end

"""
    levels(data, prior, policy, recovery, name)

Prices of one news arm from minute −120: the hour before the report, the report hour, and with
`recovery = true` the two hours after it. The report hour uses stay or reverse when `recovery` is true.
"""
function levels(data, prior::Matrix{Float64}, policy::AbstractString, recovery::Bool, name::AbstractString)

    report_policy = recovery ? "reference" : policy
    values = hcat(prior, data[("report", report_policy, "fixed")][name])
    if recovery
        values = hcat(values, data[("recovery", policy, "fixed")][name])
    end
    @assert all(values[:, 61] .== 100) && all(isfinite, values) && minimum(values) > 0
    return values
end

"""
    percentiletable(values, minutes) -> DataFrame

The 5th, 25th, 50th, 75th and 95th percentiles of each column of `values`, one row per minute.
"""
function percentiletable(values::AbstractMatrix, minutes)

    frame = DataFrame(minute_from_report_end=collect(minutes))
    for (p, name) in zip(PERCENTILES, PERCENTILE_NAMES)
        frame[!, name] = [quantile(values[:, j], p) for j in 1:size(values, 2)]
    end
    return frame
end

"""
    figure1()

The worked example of panel b: Alice sees three of her four neighbors and moves one rung down.
"""
function figure1()

    colors = [-2, -2, 0, 1]
    seen = [true, true, true, false]
    moves = [-1, -1, 0, 1, 0]  # move for each signal from −2 to 2, starting at color −1
    signal = round(Int, 2 * sum(colors[seen]) / (2 * length(colors)))
    @assert signal == -1 && -1 + moves[signal+3] == -2

    # The TikZ drawing tests the text True, so the flags are written that way.
    writetable(datafile("Fig1A-contacts.csv"),
               DataFrame(neighbor=1:4, color=colors, noticed=[s ? "True" : "False" for s in seen]))
    writetable(datafile("Fig1B-policy.csv"), DataFrame(own_color=-1, signal=-2:2, move=moves))
    return nothing
end

"""
    continuationlevels(markets, prior_close) -> Dict

Prices of the neutral and reverse markets that keep their policy from the start of the report,
as `levels[(policy, arm)]`, a markets × 120 matrix for minutes 1 to 120 after the report.
"""
function continuationlevels(markets::DataFrame, prior_close::Vector{Float64})

    extra = readtable(CONTINUATIONS)
    @assert nrow(extra) == 200 * 120 * 2 * 2
    position = Dict(seed => i for (i, seed) in enumerate(markets.seed))
    result = Dict{Tuple{String,String},Matrix{Float64}}()
    for policy in ("neutral", "reverse")
        for arm in ARMS
            m = fill(NaN, 200, 120)
            for r in eachrow(extra[(extra.policy .== policy) .& (extra.arm .== arm), :])
                i = position[r.seed]
                @assert r.prior_close == prior_close[i]
                m[i, r.minute-60] = 100 * (r.price / r.prior_close)
            end
            @assert all(isfinite, m)
            result[(policy, arm)] = m
        end
    end
    return result
end

"""
    figure2(data, prior, continued)

Median and percentile prices of every policy, assigned when the report starts (−60) or ends (0).
"""
function figure2(data, prior::Matrix{Float64}, continued)

    pieces = DataFrame[]
    for policy in PLOT_POLICIES
        for (news, arm) in (("ordinary", "background"), ("earnings", "background_earnings"))
            report = percentiletable(levels(data, prior, policy, false, news), -120:0)
            recovery = percentiletable(levels(data, prior, policy, true, news), -120:120)
            @assert report[1:61, :] == recovery[1:61, :]

            # Assigned at the report's start, each policy continues with its own markets.
            if policy == "reference"
                continuous = recovery
            else
                after = percentiletable(continued[(policy, arm)], 1:120)
                continuous = vcat(report, after)
            end
            for (assigned, frame) in ((-60, continuous), (0, recovery))
                @assert frame.minute_from_report_end == -120:120
                @assert all(Matrix(frame[61:61, collect(PERCENTILE_NAMES)]) .== 100)
                @assert all(diff(Matrix(frame[:, collect(PERCENTILE_NAMES)]); dims=2) .>= 0)
                block = copy(frame)
                block.policy .= policy
                block.news .= news
                block.assigned .= assigned
                block.n .= 200
                push!(pieces, block)
            end
        end
    end
    table = reduce(vcat, pieces)
    writetable(datafile("Fig2-price-percentiles.csv"), table)
    return table
end

"""
    supplementS1(data, curves, stats, continued)

Mean price gaps under both assignment times, the share of pairs still waiting for half recovery,
and the estimates shown in Supplementary Figure S1.
"""
function supplementS1(data, curves::DataFrame, stats::DataFrame, continued)

    # Mean gap from minute −60, with the policy assigned when the report starts or when it ends.
    gaps = DataFrame()
    for policy in PLOT_POLICIES
        report_own = vec(mean(data[("report", policy, "fixed")]["gap"]; dims=1))
        report_shared = vec(mean(data[("report", "reference", "fixed")]["gap"]; dims=1))
        recovery = vec(mean(data[("recovery", policy, "fixed")]["gap"]; dims=1))
        if policy == "reference"
            after_own = recovery
        else
            after_own = vec(mean(continued[(policy, "background_earnings")] .- continued[(policy, "background")]; dims=1))
        end
        early = vcat(0.0, report_own, after_own)
        append!(gaps, DataFrame(assigned=-60, policy=policy, minute_from_report_end=-60:120, gap_mean=early))
        if policy == "reference"
            late = vcat(0.0, report_shared, recovery)
            append!(gaps, DataFrame(assigned=0, policy=policy, minute_from_report_end=-60:120, gap_mean=late))
        else
            late = vcat(report_shared[end], recovery)
            append!(gaps, DataFrame(assigned=0, policy=policy, minute_from_report_end=0:120, gap_mean=late))
        end
    end
    @assert -90 < minimum(gaps.gap_mean) && maximum(gaps.gap_mean) < 5
    writetable(datafile("FigS1-gaps.csv"), gaps)

    # Share of the 199 eligible pairs still waiting for half recovery, from minute 0.
    waiting = DataFrame()
    for policy in PLOT_POLICIES
        curve = sort(bysegment(curves, "recovery", policy, "fixed"), :minute)
        append!(waiting, DataFrame(policy=policy, minute=0:120, waiting_percent=100 .* vcat(1.0, curve.waiting_fraction)))
    end
    writetable(datafile("FigS1-waiting.csv"), waiting)

    # Minimum and final gaps by policy, and the two contrasts with their neighbor comparisons.
    keep = falses(nrow(stats))
    for (k, r) in enumerate(eachrow(stats))
        own = r.phase == "report" && r.metric in ("worst_gap", "gap_end") && r.policy in PLOT_POLICIES && r.observers == "fixed"
        depth = r.phase == "report" && r.metric == "gap_end" && r.policy == "reference-neutral"
        wait = r.phase == "recovery" && r.metric == "waiting_minutes" && r.policy in ("reverse-neutral", PLOT_POLICIES...)
        keep[k] = own || depth || wait
    end
    selected = stats[keep, :]
    for policy in PLOT_POLICIES
        row = selected[(selected.metric .== "gap_end") .& (selected.policy .== policy), :]
        @assert isapprox(row.mean[1], mean(data[("report", policy, "fixed")]["gap"][:, end]))
    end
    writetable(datafile("FigS1-estimates.csv"), selected)
    return nothing
end

"""
    recoveryshares(pairs, markets, weights) -> DataFrame

Share of the eligible pairs in which stay or reverse, or reverse, first reached half recovery, and
the share in which neither did within two hours, with 95% intervals.
"""
function recoveryshares(pairs::DataFrame, markets::DataFrame, weights::Matrix{Float64})

    # An unconfirmed wait ranks after any confirmation, even one at the two-hour limit.
    outcome = zeros(200, 3)
    eligible = zeros(200)
    row_of = Dict(seed => k for (k, seed) in enumerate(pairs.seed))
    for (i, seed) in enumerate(markets.seed)
        if !haskey(row_of, seed)
            continue
        end
        r = pairs[row_of[seed], :]
        reference = r.reference_unconfirmed ? Inf : Float64(r.reference_minutes)
        reverse = r.reverse_unconfirmed ? Inf : Float64(r.reverse_minutes)
        outcome[i, :] = [reference < reverse, reverse < reference, isinf(reference) && isinf(reverse)]
        eligible[i] = 1
    end
    @assert sum(outcome; dims=2) == reshape(eligible, :, 1)

    n = weights * eligible
    shares = (weights * outcome) ./ n
    counts = vec(sum(outcome; dims=1))
    return DataFrame(first=["reference", "reverse", "neither"], n=nrow(pairs), count=Int.(counts),
                     share=counts ./ nrow(pairs), lower=[quantile(shares[:, k], 0.025) for k in 1:3],
                     upper=[quantile(shares[:, k], 0.975) for k in 1:3], confidence=0.95)
end

"""
    interval(draws)

The 2.5th and 97.5th percentiles of the finite draws.
"""
function interval(draws::AbstractVector)
    kept = filter(isfinite, draws)
    return quantile(kept, 0.025), quantile(kept, 0.975)
end

"""
    figure3(protocol, markets, data, ends, stats, weights)

Transition matrices, forecasts, recovery order and the forecast table, from the ordinary fits.
"""
function figure3(protocol, markets::DataFrame, data, ends::DataFrame, stats::DataFrame, weights::Matrix{Float64})

    fits = protocol["forecasts"]
    half = readtable(joinpath(ANALYSIS_DIR, "mode-uncertainty.csv"))
    predictions = readtable(joinpath(ANALYSIS_DIR, "gap-forecasts.csv"))
    errors = readtable(joinpath(ANALYSIS_DIR, "forecast-errors.csv"))
    @assert fits["lag"] == 30 && fits["volume_cut"] == 998 && Float64.(fits["price_cuts"]) == [0.75, 1, 1.25]

    # The transition matrix of each policy, checked against its decay factor and half-life.
    transitions = DataFrame()
    statefit = DataFrame()
    start = data[("report", "reference", "fixed")]["gap"][:, end]
    for policy in PLOT_POLICIES
        fit = fits[policy]["mode"]
        P = permutedims(reduce(hcat, [Float64.(row) for row in fit["matrix"]]))
        @assert isapprox(vec(sum(P; dims=2)), ones(8)) && minimum(P) >= 0 && maximum(P) <= 0.8
        @assert isapprox(secondeigenvalue(P), fit["factor"]; rtol=1e-10)
        @assert isapprox(halflife(fit["factor"]), half.minutes[half.policy .== policy][1]; rtol=1e-10)
        @assert sum(fit["counts"]) == 80 * 6 * 356
        for j in 1:8
            for k in 1:8
                push!(transitions, (policy=policy, initial_state=j, final_state=k, probability=P[j, k],
                                    departures=Int(fit["counts"][j]), factor=fit["factor"]))
            end
        end
        push!(statefit, (policy=policy, states=length(fit["counts"]), departures=Int(sum(fit["counts"])),
                         state_price_r2=fit["state_price_r2"]))

        # Every forecast shrinks the shared starting gap by its factor every 30 minutes.
        forecast = sort(predictions[predictions.policy .== policy, :], [:seed, :minutes])
        observed = data[("recovery", policy, "fixed")]["gap"]
        position = Dict(seed => i for (i, seed) in enumerate(markets.seed))
        @assert isapprox(forecast.start, [start[position[s]] for s in forecast.seed])
        @assert isapprox(forecast.observed, [observed[position[s], m] for (s, m) in zip(forecast.seed, forecast.minutes)]; atol=1e-9)
        for (method, rate) in (("policy_rate", fit["factor"]), ("price_only", fits[policy]["price_only"]["factor"]),
                               ("common", fits["common"]), ("immediate", 0.0), ("frozen", 1.0))
            @assert isapprox(forecast[!, method], forecast.start .* rate .^ (forecast.minutes ./ 30); atol=1e-9)
        end
    end
    writetable(datafile("Fig3-transitions.csv"), transitions)
    writetable(datafile("Fig3-state-fit.csv"), statefit)
    writetable(datafile("Fig3-half-lives.csv"), half)
    writetable(datafile("Fig3-price-errors.csv"), errors[errors.metric .== "mean_absolute_error", :])

    # Mean starting gap, simulated gap and forecast at each horizon.
    means = combine(groupby(predictions, [:policy, :minutes]; sort=true),
                    :start => mean => :start, :observed => mean => :observed, :policy_rate => mean => :policy_rate)
    writetable(datafile("Fig3-forecasts.csv"), means)

    # Compare the waits of stay or reverse and reverse within the same initial decline.
    recovery = ends[(ends.phase .== "recovery") .& (ends.observers .== "fixed"), :]
    pairs = DataFrame()
    for seed in markets.seed
        reference = recovery[(recovery.seed .== seed) .& (recovery.policy .== "reference"), :][1, :]
        reverse = recovery[(recovery.seed .== seed) .& (recovery.policy .== "reverse"), :][1, :]
        @assert reference.shared_gap == reverse.shared_gap
        if reference.shared_gap >= 0
            continue
        end
        for r in (reference, reverse)
            @assert 5 <= r.waiting_minutes <= 120 && r.unconfirmed in (0, 1)
            @assert r.unconfirmed == 0 || r.waiting_minutes == 120
        end
        push!(pairs, (seed=seed, initial_gap=reference.shared_gap,
                      reference_minutes=Int(reference.waiting_minutes), reference_unconfirmed=reference.unconfirmed == 1,
                      reverse_minutes=Int(reverse.waiting_minutes), reverse_unconfirmed=reverse.unconfirmed == 1,
                      change_minutes=Int(reverse.waiting_minutes - reference.waiting_minutes)))
    end
    @assert nrow(pairs) == 199
    sort!(pairs, [:change_minutes, :seed])
    writetable(datafile("Fig3-paired-waits.csv"), pairs)
    shares = recoveryshares(pairs, markets, weights)

    # The counts agree with the paired wait estimate, which caps each wait at 120 minutes.
    estimate = stats[(stats.policy .== "reverse-reference") .& (stats.metric .== "waiting_minutes") .&
                     (stats.observers .== "fixed"), :][1, :]
    @assert isapprox(mean(pairs.change_minutes), estimate.mean)
    @assert shares.count[1:2] == [estimate.positive, estimate.negative]
    writetable(datafile("Fig3-recovery-shares.csv"), shares)

    forecasttable(protocol, markets, data, stats, weights, half)
    return nothing
end

"""
    forecasttable(protocol, markets, data, stats, weights, half)

Forecast and simulated mean shortfalls one hour after the report, with 95% intervals. Draw k of
the training markets is paired with draw k of the report pairs, because the two samples are disjoint.
"""
function forecasttable(protocol, markets::DataFrame, data, stats::DataFrame, weights::Matrix{Float64}, half::DataFrame)

    cut = protocol["forecasts"]["volume_cut"]
    training = trainingweights()
    start = data[("report", "reference", "fixed")]["gap"][:, end]
    start_draws = (weights * start) ./ 200
    forecast = Dict{String,Vector{Float64}}()
    simulated = Dict{String,Vector{Float64}}()
    points = Dict{String,Tuple{Float64,Float64}}()
    rows = DataFrame()
    for policy in PLOT_POLICIES

        # The shortfall is the control price minus the report price, so it is the negated gap.
        h = half.minutes[half.policy .== policy][1]
        point_forecast = -mean(start) * 0.5^(60 / h)
        observed = data[("recovery", policy, "fixed")]["gap"][:, 60]
        draws = halflifedraws(marketcounts(policy, cut), training)
        forecast[policy] = -start_draws .* 0.5 .^ (60 ./ draws)
        simulated[policy] = -(weights * observed) ./ 200
        points[policy] = (point_forecast, -mean(observed))
        miss = simulated[policy] .- forecast[policy]
        f = interval(forecast[policy])
        s = interval(simulated[policy])
        m = interval(miss)
        push!(rows, (row=policy, forecast=point_forecast, forecast_low=f[1], forecast_high=f[2],
                     simulated=-mean(observed), simulated_low=s[1], simulated_high=s[2],
                     miss=-mean(observed) - point_forecast, miss_low=m[1], miss_high=m[2],
                     forecast_positive=NaN))
    end

    # Differences between policies use the same draws. The simulated ones equal the study's estimates.
    for (a, b) in (("reverse", "reference"), ("reference", "neutral"), ("reverse", "neutral"))
        f = forecast[a] .- forecast[b]
        s = simulated[a] .- simulated[b]
        saved = stats[(stats.phase .== "recovery") .& (stats.metric .== "gap_60") .& (stats.observers .== "fixed") .&
                      (stats.policy .== "$a-$b"), :][1, :]
        @assert isapprox(collect(interval(s)), [-saved.upper, -saved.lower]; atol=1e-9)
        fi = interval(f)
        si = interval(s)
        push!(rows, (row="$a minus $b", forecast=points[a][1] - points[b][1], forecast_low=fi[1], forecast_high=fi[2],
                     simulated=points[a][2] - points[b][2], simulated_low=si[1], simulated_high=si[2],
                     miss=NaN, miss_low=NaN, miss_high=NaN, forecast_positive=mean(filter(isfinite, f) .> 0)))
    end
    writetable(datafile("Fig3-forecast-table.csv"), rows)
    return rows
end

"""
    recoveryactivity(markets) -> (diff, accounting)

Read the minute records of the two hours after the report. Returns `diff[(policy, observers)][name]`,
a markets × 120 matrix of report minus control, and the totals of each news arm.
"""
function recoveryactivity(markets::DataFrame)

    names_out = ("volume", "net_sales", "repeated_fills", "other_fills")
    diff = Dict{Tuple{String,String},Dict{String,Matrix{Float64}}}()
    for policy in POLICIES
        for observers in OBSERVERS
            diff[(policy, observers)] = Dict(name => zeros(200, 120) for name in names_out)
        end
    end
    totals = Dict{Tuple{String,String,String},Vector{Float64}}()
    for (i, market) in enumerate(eachrow(markets))
        frame = readtable(joinpath(STUDY_DIR, "experiment", "wait-1", "$(market.graph)-$(market.seed).csv.gz"))
        frame = frame[frame.phase .== "recovery", :]
        for policy in POLICIES
            for observers in OBSERVERS
                for (sign, arm) in ((-1, "background"), (1, "background_earnings"))
                    rows = frame[(frame.policy .== policy) .& (frame.observers .== observers) .& (frame.arm .== arm), :]
                    @assert rows.minute == 61:180
                    volume = Float64.(rows.purchases .+ rows.sales)
                    new_repeats = rows.repeated_fills .- rows.inherited_repeated_fills

                    # Orders already waiting fill only in the first minute, and neutral has no later repeats.
                    @assert all(0 .<= rows.inherited_repeated_fills .<= rows.inherited)
                    @assert all(0 .<= new_repeats .<= volume .- rows.inherited)
                    @assert all(rows.inherited[2:end] .== 0)
                    if policy == "neutral"
                        @assert all(rows.repeated_fills[2:end] .== 0)
                    end
                    d = diff[(policy, observers)]
                    d["volume"][i, :] .+= sign .* volume
                    d["net_sales"][i, :] .+= sign .* (rows.sales .- rows.purchases)
                    d["repeated_fills"][i, :] .+= sign .* rows.repeated_fills
                    d["other_fills"][i, :] .+= sign .* (volume .- rows.repeated_fills)
                    key = (policy, observers, arm)
                    add = [sum(volume), sum(rows.repeated_fills), sum(new_repeats), sum(rows.inherited_repeated_fills),
                           sum(rows.inherited)]
                    totals[key] = get(totals, key, zeros(5)) .+ add
                end
            end
        end
    end
    accounting = DataFrame()
    for policy in sort(collect(POLICIES))
        for observers in OBSERVERS
            for arm in ARMS
                t = totals[(policy, observers, arm)]
                push!(accounting, (policy=policy, observers=observers, arm=arm, volume=Int(t[1]), repeated_fills=Int(t[2]),
                                   new_repeated_fills=Int(t[3]), inherited_repeated_fills=Int(t[4]), inherited=Int(t[5])))
            end
        end
    end
    return diff, accounting
end

"""
    figure4(markets, ends, stats, weights)

Extra trading in the two hours after the report: minute curves with 95% bands, two-hour totals,
rapid-repeat shares and the volume table.
"""
function figure4(markets::DataFrame, ends::DataFrame, stats::DataFrame, weights::Matrix{Float64})

    diff, accounting = recoveryactivity(markets)
    writetable(datafile("Fig4-repeat-accounting.csv"), accounting)

    # Each market's two-hour mean difference equals its saved outcome.
    for policy in POLICIES
        for observers in OBSERVERS
            outcome = bysegment(ends, "recovery", policy, observers)
            for name in ("volume", "net_sales", "repeated_fills")
                @assert isapprox(vec(mean(diff[(policy, observers)][name]; dims=2)), outcome[!, "extra_"*name]; atol=1e-9)
            end
        end
    end

    # Mean extra trading at each minute, and its 95% band from the paired resamples.
    activity = DataFrame()
    intervals = DataFrame()
    shares = DataFrame()
    for policy in sort(collect(POLICIES))
        for observers in OBSERVERS
            d = diff[(policy, observers)]
            draws_by_minute = (weights * d["volume"]) ./ 200
            append!(activity, DataFrame(policy=policy, observers=observers, minute=1:120,
                                        volume=vec(mean(d["volume"]; dims=1)), net_sales=vec(mean(d["net_sales"]; dims=1)),
                                        repeated_fills=vec(mean(d["repeated_fills"]; dims=1)),
                                        other_fills=vec(mean(d["other_fills"]; dims=1))))
            append!(intervals, DataFrame(policy=policy, observers=observers, minute=1:120,
                                         lower=[quantile(draws_by_minute[:, j], 0.025) for j in 1:120],
                                         upper=[quantile(draws_by_minute[:, j], 0.975) for j in 1:120], confidence=0.95))

            # Rapid repeats as a share of the extra fills, pooled over markets before dividing.
            totals = vec(sum(d["volume"]; dims=2))
            repeats = vec(sum(d["repeated_fills"]; dims=2))
            draws = weights * totals
            @assert minimum(draws) > 0
            estimate = stats[(stats.phase .== "recovery") .& (stats.metric .== "extra_volume") .&
                             (stats.policy .== policy) .& (stats.observers .== observers), :][1, :]
            @assert isapprox(collect(interval(draws ./ (200 * 120))), [estimate.lower, estimate.upper]; rtol=1e-12)
            ratio = (weights * repeats) ./ draws
            push!(shares, (policy=policy, observers=observers, n=200, share=sum(repeats) / sum(totals),
                           lower=quantile(ratio, 0.025), upper=quantile(ratio, 0.975), confidence=0.95))
        end
    end
    writetable(datafile("Fig4-activity.csv"), activity)
    writetable(datafile("Fig4-volume-intervals.csv"), intervals)
    writetable(datafile("Fig4-repeat-shares.csv"), shares)
    keep = (stats.phase .== "recovery") .& in.(stats.policy, Ref(POLICIES)) .&
           in.(stats.metric, Ref(("extra_volume", "extra_net_sales", "extra_repeated_fills")))
    writetable(datafile("Fig4-estimates.csv"), stats[keep, :])
    volumetable(ends, stats, weights)
    return nothing
end

"""
    volumetable(ends, stats, weights)

Control volume, extra volume, the increase as a percentage of the control, and rapid-repeat shares
in both markets, with 95% intervals, followed by the differences in the increase.
"""
function volumetable(ends::DataFrame, stats::DataFrame, weights::Matrix{Float64})

    rows = DataFrame()
    ratio_draws = Dict{Tuple{String,String},Vector{Float64}}()
    for policy in PLOT_POLICIES
        for observers in OBSERVERS
            m = bysegment(ends, "recovery", policy, observers)
            c = m.ordinary_volume
            r = m.earnings_volume
            cr = m.ordinary_repeated_fills
            rr = m.earnings_repeated_fills

            # The extra volume and its interval equal the study's own estimate.
            extra = (weights * (r .- c)) ./ 200
            saved = stats[(stats.phase .== "recovery") .& (stats.metric .== "extra_volume") .&
                          (stats.policy .== policy) .& (stats.observers .== observers), :][1, :]
            @assert isapprox(mean(r .- c), saved.mean) && isapprox(collect(interval(extra)), [saved.lower, saved.upper]; rtol=1e-12)

            ratio = 100 .* ((weights * r) ./ (weights * c) .- 1)
            ratio_draws[(policy, observers)] = ratio
            share_c = 100 .* (weights * cr) ./ (weights * c)
            share_r = 100 .* (weights * rr) ./ (weights * r)
            push!(rows, (policy=policy, observers=observers, control=mean(c), report=mean(r), extra=mean(r .- c),
                         extra_low=interval(extra)[1], extra_high=interval(extra)[2],
                         increase=100 * (mean(r) / mean(c) - 1), increase_low=interval(ratio)[1], increase_high=interval(ratio)[2],
                         repeats_control=100 * sum(cr) / sum(c), repeats_control_low=interval(share_c)[1],
                         repeats_control_high=interval(share_c)[2], repeats_report=100 * sum(rr) / sum(r),
                         repeats_report_low=interval(share_r)[1], repeats_report_high=interval(share_r)[2]))
        end
    end
    writetable(datafile("Fig4-volume-table.csv"), rows)

    # Differences in the percentage increase, in percentage points.
    contrasts = DataFrame()
    increase = Dict((r.policy, r.observers) => r.increase for r in eachrow(rows))
    for (name, a, b) in (("reverse minus reference, fixed", ("reverse", "fixed"), ("reference", "fixed")),
                         ("reference minus neutral, fixed", ("reference", "fixed"), ("neutral", "fixed")),
                         ("reverse: redrawn minus fixed", ("reverse", "sampled"), ("reverse", "fixed")),
                         ("reference: redrawn minus fixed", ("reference", "sampled"), ("reference", "fixed")),
                         ("neutral: redrawn minus fixed", ("neutral", "sampled"), ("neutral", "fixed")))
        d = interval(ratio_draws[a] .- ratio_draws[b])
        push!(contrasts, (contrast=name, increase_difference=increase[a] - increase[b], low=d[1], high=d[2]))
    end
    writetable(datafile("Fig4-volume-contrasts.csv"), contrasts)
    return rows, contrasts
end

"""
    run()

Check the analysis outputs against each other and write every figure source table.
"""
function run()

    protocol = readprotocol()
    markets = studymarkets(protocol)
    paths = readtable(joinpath(ANALYSIS_DIR, "price-paths.csv.gz"))
    ends = readtable(joinpath(ANALYSIS_DIR, "market-endpoints.csv"))
    curves = readtable(joinpath(ANALYSIS_DIR, "time-courses.csv"))
    stats = readtable(joinpath(ANALYSIS_DIR, "estimates.csv"))
    weights = seedweights(markets.graph, protocol["protocol"]["bootstrap_seed"])

    data = pricearrays(markets, paths, ends, curves)
    prior = priorprices(markets, ends)
    prior_close = bysegment(ends, "report", "reference", "fixed").prior_close
    continued = continuationlevels(markets, prior_close)

    figure1()
    figure2(data, prior, continued)
    figure3(protocol, markets, data, ends, stats, weights)
    figure4(markets, ends, stats, weights)
    supplementS1(data, curves, stats, continued)
    println("Wrote the source tables of Figures 1–4, Supplementary Figure S1 and both tables to ", FIGURE_DATA_DIR)
    return nothing
end

run()
