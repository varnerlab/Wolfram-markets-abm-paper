# Estimate the paired policy comparisons and score the ordinary-trading forecasts.
# Reads the 200 experiment markets and writes, in analysis/: market-endpoints.csv, time-courses.csv,
# price-paths.csv.gz, network-summary.csv, estimates.csv, gap-forecasts.csv, forecast-errors.csv
# and exposure.csv.
include(joinpath(@__DIR__, "PaperCommon.jl"))
include(joinpath(@__DIR__, "ModeFits.jl"))
include(joinpath(@__DIR__, "MarketRecords.jl"))

# Columns of the minute records, in the order of the last axis of each market array.
const VARIABLES = ("price", "purchases", "sales", "placed", "repeats", "repeated_fills", "inherited",
                   "start_a", "start_b", "end_a", "end_b")
const PHASES = (("report", 60), ("recovery", 120))  # phase name and its length in minutes
const HORIZONS = (30, 60, 90, 120)
const PRIMARY = (("report", "gap_end", "reference-neutral", "fixed"),
                 ("recovery", "waiting_minutes", "reverse-neutral", "fixed"))

"""
    loadmarkets(markets) -> (prior_close, tape)

Arrange the minute records as `tape[(phase, policy, observers)]`, an array indexed by market, news
arm (1 background, 2 report), minute and variable. Prices are scaled to a prior close of 100.
"""
function loadmarkets(markets::DataFrame)

    tape = Dict{Tuple{String,String,String},Array{Float64,4}}()
    for (phase, minutes) in PHASES
        for policy in POLICIES
            for observers in OBSERVERS
                tape[(phase, policy, observers)] = zeros(nrow(markets), 2, minutes, length(VARIABLES))
            end
        end
    end
    prior = zeros(nrow(markets))
    for (i, market) in enumerate(eachrow(markets))
        frame = readmarket(market.seed, market.graph)
        prior[i] = frame.prior_close[1]
        for group in groupby(frame, [:phase, :policy, :observers, :arm])
            key = (String(group.phase[1]), String(group.policy[1]), String(group.observers[1]))
            arm = findfirst(==(group.arm[1]), ARMS)
            for (k, name) in enumerate(VARIABLES)
                tape[key][i, arm, :, k] = Float64.(group[!, name])
            end
        end
    end

    # Express prices per 100 of the shared prior close.
    for block in values(tape)
        for i in 1:nrow(markets)
            block[i, :, :, 1] .*= 100 / prior[i]
        end
        @assert all(isfinite, block)
    end
    return prior, tape
end

"""
    pricegap(values)

Report price minus background price for each market and minute. A negative gap means the report
market trades below its matched control.
"""
pricegap(values::Array{Float64,4}) = values[:, 2, :, 1] .- values[:, 1, :, 1]

"""
    halfrecovery(gaps, start) -> (minutes, unconfirmed)

Minutes until the gap first stays at or above half the starting gap for five consecutive closes.
Waits are capped at 120 minutes, with `unconfirmed = 1` when the fifth close never arrives. Markets
that did not start below their control get `NaN` for both.
"""
function halfrecovery(gaps::AbstractMatrix, start::AbstractVector)

    n = size(gaps, 1)
    minutes = fill(NaN, n)
    unconfirmed = fill(NaN, n)
    for i in 1:n
        if start[i] >= 0
            continue
        end
        streak = 0
        minutes[i] = 120
        unconfirmed[i] = 1
        for t in 1:size(gaps, 2)
            streak = gaps[i, t] >= start[i] / 2 ? streak + 1 : 0
            if streak == 5
                minutes[i] = t
                unconfirmed[i] = 0
                break
            end
        end
    end
    return minutes, unconfirmed
end

"""
    testhalfrecovery()

Check early crossings, late confirmation, censoring and nonnegative starts.
"""
function testhalfrecovery()

    g = fill(-40.0, 5, 120)
    g[1, 1:5] .= -20
    g[2, 1:4] .= -19
    g[2, 6:10] .= 0
    g[3, end-4:end] .= -19
    minutes, unconfirmed = halfrecovery(g, [-40.0, -40.0, -40.0, -40.0, 1.0])
    @assert isequal(minutes, [5.0, 10.0, 120.0, 120.0, NaN])
    @assert isequal(unconfirmed, [0.0, 0.0, 0.0, 1.0, NaN])
    return nothing
end

"""
    measurements(values, phase, start) -> Vector{Pair{String,Vector{Float64}}}

One observation per market for every outcome, each formed inside a matched pair.
"""
function measurements(values::Array{Float64,4}, phase::AbstractString, start::AbstractVector)

    g = pricegap(values)
    result = Pair{String,Vector{Float64}}["gap_60" => g[:, 60], "gap_end" => g[:, end],
                                          "mean_gap" => vec(mean(g; dims=2))]
    if phase == "report"
        push!(result, "worst_gap" => vec(minimum(g; dims=2)))
    else
        minutes, unconfirmed = halfrecovery(g, start)
        push!(result, "waiting_minutes" => minutes)
        push!(result, "unconfirmed" => unconfirmed)
    end

    # Average each count over the phase, in both markets of a pair, and take the difference.
    columns = Dict{String,Vector{Float64}}()
    for k in 2:7
        name = VARIABLES[k]
        average = dropdims(mean(values[:, :, :, k]; dims=3); dims=3)
        for (prefix, value) in (("ordinary_", average[:, 1]), ("earnings_", average[:, 2]),
                                ("extra_", average[:, 2] .- average[:, 1]))
            push!(result, prefix * name => value)
            columns[prefix*name] = value
        end
    end
    for prefix in ("ordinary_", "earnings_", "extra_")
        push!(result, prefix * "volume" => columns[prefix*"purchases"] .+ columns[prefix*"sales"])
        push!(result, prefix * "net_sales" => columns[prefix*"sales"] .- columns[prefix*"purchases"])
    end

    # The change in each dealer's holdings, report market minus control.
    inventory = Dict{String,Vector{Float64}}()
    for venue in ("a", "b")
        last_k = findfirst(==("end_" * venue), VARIABLES)
        first_k = findfirst(==("start_" * venue), VARIABLES)
        delta = values[:, :, end, last_k] .- values[:, :, 1, first_k]
        inventory[venue] = delta[:, 2] .- delta[:, 1]
        push!(result, "extra_inventory_" * venue => inventory[venue])
    end
    net = columns["extra_sales"] .- columns["extra_purchases"]
    @assert isapprox(inventory["a"] .+ inventory["b"], net .* size(g, 2); atol=1e-8)
    return result
end

"""
    summarize(fields, labels, weights) -> DataFrame

Mean, median and percentile interval of each outcome. Each draw weights the markets by its
resampling counts and divides by the weight of the markets with a finite value.
"""
function summarize(fields::Vector{Vector{Float64}}, labels::Vector, weights::Matrix{Float64})

    rows = DataFrame()
    for (v, label) in zip(fields, labels)
        finite = isfinite.(v)
        denominator = weights * Float64.(finite)
        @assert all(denominator .> 0)
        estimates = (weights * ifelse.(finite, v, 0.0)) ./ denominator

        # The two primary comparisons use 97.5% intervals, all others 95%.
        primary = get(label, :primary, false)
        level = primary ? 0.975 : 0.95
        tail = (1 - level) / 2
        push!(rows, (; label..., n=count(finite), mean=nanmean(v), median=nanmedian(v),
                     lower=quantile(estimates, tail), upper=quantile(estimates, 1 - tail),
                     confidence=level, positive=count(v .> 0), negative=count(v .< 0)))
    end
    return rows
end

"""
    endpoints(markets, tape, start, weights)

Estimate every outcome for each policy, each difference between policies and each change from
fixed to redrawn neighbors. Writes the market, curve, network and estimate tables.
"""
function endpoints(markets::DataFrame, tape, start::Vector{Float64}, weights::Matrix{Float64})

    measured = Dict{Tuple{String,String,String},Vector{Pair{String,Vector{Float64}}}}()
    raw = DataFrame[]
    curves = DataFrame()
    paths = DataFrame[]
    for (phase, minutes) in PHASES
        for policy in POLICIES
            for observers in OBSERVERS
                values = tape[(phase, policy, observers)]
                y = measurements(values, phase, start)
                measured[(phase, policy, observers)] = y

                # One row per market with every outcome.
                frame = copy(markets)
                frame.phase .= phase
                frame.policy .= policy
                frame.observers .= observers
                frame.shared_gap = start
                for (name, value) in y
                    frame[!, name] = value
                end
                push!(raw, frame)

                # Mean and percentiles of each price series at every minute.
                g = pricegap(values)
                outcome = Dict(y)
                eligible = start .< 0
                waiting_sum = 0.0
                for j in 1:minutes
                    curve = Pair{Symbol,Any}[:phase => phase, :policy => policy, :observers => observers, :minute => j]
                    for (label, v) in (("ordinary", values[:, 1, j, 1]), ("earnings", values[:, 2, j, 1]), ("gap", g[:, j]))
                        push!(curve, Symbol(label * "_mean") => mean(v))
                        push!(curve, Symbol(label * "_p10") => quantile(v, 0.1))
                        push!(curve, Symbol(label * "_median") => quantile(v, 0.5))
                        push!(curve, Symbol(label * "_p90") => quantile(v, 0.9))
                    end
                    if phase == "recovery"
                        # Share of eligible pairs still waiting after minute j; the last minute uses the censored share.
                        if j < 120
                            waiting = count(outcome["waiting_minutes"][eligible] .> j) / count(eligible)
                            waiting_sum += waiting
                        else
                            waiting = nanmean(outcome["unconfirmed"])
                        end
                        push!(curve, :waiting_fraction => waiting)
                    end
                    push!(curves, NamedTuple(curve); cols=:union)
                end

                # The mean wait equals one minute plus the waiting shares after minutes 1 to 119.
                if phase == "recovery"
                    @assert isapprox(waiting_sum + 1, nanmean(outcome["waiting_minutes"]); atol=1e-10)
                end
                push!(paths, DataFrame(seed=repeat(markets.seed; inner=minutes), graph=repeat(markets.graph; inner=minutes),
                                       phase=phase, policy=policy, observers=observers,
                                       minute=repeat(1:minutes; outer=nrow(markets)),
                                       ordinary=vec(permutedims(values[:, 1, :, 1])),
                                       earnings=vec(permutedims(values[:, 2, :, 1])), gap=vec(permutedims(g))))
            end
        end
    end

    # Contrasts between policies and between neighbor arrangements, always within a seed.
    fields = Vector{Vector{Float64}}()
    labels = NamedTuple[]
    network = DataFrame()
    detailed = ("gap_end", "gap_60", "waiting_minutes", "unconfirmed", "extra_volume", "extra_net_sales")
    graphs_sorted = sort(unique(markets.graph))
    for (phase, _) in PHASES
        for metric in first.(measured[(phase, "reference", "fixed")])
            comparisons = Tuple{String,Union{Nothing,String}}[(p, nothing) for p in POLICIES]
            append!(comparisons, [("reference", "neutral"), ("reverse", "neutral"), ("reverse", "reference")])
            for (a, b) in comparisons
                name = b === nothing ? a : "$a-$b"
                vals = Dict{String,Vector{Float64}}()
                for observers in OBSERVERS
                    vals[observers] = copy(Dict(measured[(phase, a, observers)])[metric])
                    if b !== nothing
                        vals[observers] .-= Dict(measured[(phase, b, observers)])[metric]
                    end
                end
                vals["sampled-fixed"] = vals["sampled"] .- vals["fixed"]
                for observers in ("fixed", "sampled", "sampled-fixed")
                    v = vals[observers]
                    label = (phase=phase, metric=metric, policy=name, observers=observers,
                             primary=(phase, metric, name, observers) in PRIMARY)
                    push!(fields, v)
                    push!(labels, label)
                    if metric in detailed
                        for graph in graphs_sorted
                            index = markets.graph .== graph
                            push!(network, (; label..., graph=graph, n=count(isfinite, v[index]), mean=nanmean(v[index])))
                        end
                    end
                end
            end
        end
    end
    summary = summarize(fields, labels, weights)
    @assert count(summary.primary) == 2
    return vcat(raw...; cols=:union), curves, reduce(vcat, paths), network, summary
end

"""
    predictions(markets, tape, start, forecasts, weights)

Score the frozen forecasts of each market's gap at 30, 60, 90 and 120 minutes, fixed neighbors.
"""
function predictions(markets::DataFrame, tape, start::Vector{Float64}, forecasts, weights::Matrix{Float64})

    details = DataFrame()
    fields = Vector{Vector{Float64}}()
    labels = NamedTuple[]
    for policy in POLICIES
        factors = ("common" => forecasts["common"], "policy_rate" => forecasts[policy]["mode"]["factor"],
                   "price_only" => forecasts[policy]["price_only"]["factor"], "immediate" => 0.0, "frozen" => 1.0)
        g = pricegap(tape[("recovery", policy, "fixed")])
        observed = g[:, collect(HORIZONS)]

        # Each forecast shrinks the starting gap by its factor every 30 minutes.
        predicted = Dict{String,Matrix{Float64}}()
        for (name, factor) in factors
            predicted[name] = start .* (factor .^ (collect(HORIZONS) ./ 30))'
        end
        for (j, h) in enumerate(HORIZONS)
            block = copy(markets)
            block.policy .= policy
            block.minutes .= h
            block.start = start
            block.observed = observed[:, j]
            for (name, _) in factors
                block[!, name] = predicted[name][:, j]
            end
            append!(details, block)
        end

        # Mean absolute error over the four horizons, and its change relative to the policy rate.
        losses = Dict{String,Vector{Float64}}()
        for (name, _) in factors
            losses[name] = vec(mean(abs.(predicted[name] .- observed); dims=2))
        end
        for (name, _) in factors
            push!(fields, losses[name])
            push!(labels, (policy=policy, method=name, metric="mean_absolute_error"))
            if name != "policy_rate"
                push!(fields, losses[name] .- losses["policy_rate"])
                push!(labels, (policy=policy, method=name, metric="improvement_with_policy_rate"))
            end
        end
    end
    return details, summarize(fields, labels, weights)
end

"""
    run()

Load the experiment, check its exposure counts, estimate every comparison and score the forecasts.
"""
function run()

    protocol = readprotocol()
    testhalfrecovery()
    markets = studymarkets(protocol)
    prior, tape = loadmarkets(markets)

    # Check ordinary-news response counts before interpreting any outcome.
    exposure = DataFrame()
    for market in eachrow(markets)
        push!(exposure, checkexposure(joinpath(STUDY_DIR, "experiment", "wait-1"), market.graph, market.seed))
    end
    @assert isapprox(exposure.last_trade, prior)

    # Every recovery branch starts from the gap of the stay-or-reverse market at the end of the report.
    start = pricegap(tape[("report", "reference", "fixed")])[:, end]
    weights = seedweights(markets.graph, protocol["protocol"]["bootstrap_seed"])
    markets.prior_close = prior
    raw, curves, paths, network, summary = endpoints(markets, tape, start, weights)
    details, scores = predictions(markets, tape, start, protocol["forecasts"], weights)

    writetable(joinpath(ANALYSIS_DIR, "exposure.csv"), exposure)
    writetable(joinpath(ANALYSIS_DIR, "market-endpoints.csv"), raw)
    writetable(joinpath(ANALYSIS_DIR, "time-courses.csv"), curves)
    writetable(joinpath(ANALYSIS_DIR, "price-paths.csv.gz"), paths)
    writetable(joinpath(ANALYSIS_DIR, "network-summary.csv"), network)
    writetable(joinpath(ANALYSIS_DIR, "estimates.csv"), summary)
    writetable(joinpath(ANALYSIS_DIR, "gap-forecasts.csv"), details)
    writetable(joinpath(ANALYSIS_DIR, "forecast-errors.csv"), scores)
    show(summary[summary.primary, :]; allcols=true)
    println()
    return nothing
end

run()
