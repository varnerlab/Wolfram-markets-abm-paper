# Compute the supplementary comparisons: six policies in 80 markets, larger orders, the delayed next
# order in 200 markets, and whether the number of waiting sellers improves the volume and price forecasts.
# Writes supplement/ in the Julia output folder: paired-<condition>.csv, control-effects.csv,
# rates.csv, forecast-errors.csv and volume-errors-by-seed.csv.
include(joinpath(@__DIR__, "PaperCommon.jl"))
include(joinpath(@__DIR__, "GrowthFacts.jl"))
include(joinpath(@__DIR__, "ModeFits.jl"))

const SUPPLEMENT_INPUT = joinpath(STUDY_DIR, "supplement")
const SUPPLEMENT_OUTPUT = joinpath(OUTPUT_DIR, "supplement")

# Conditions of the 80-market sample, with the number of shares per order where the size varies.
const CONDITIONS = ("reference", "thirds", "stay_neutral", "reverse", "neutral", "stay_reverse", "ten", "hundred")
const SHARES_PER_ORDER = Dict("reference" => 1, "ten" => 10, "hundred" => 10)

# Evaluation samples: first seed and number of markets in each cohort, and the resampling seed.
const SAMPLES = (("peers", ((48001, 40), (49001, 40)), 415),
                 ("timing", ((57001, 200),), 20261217),
                 ("volume_check", ((47001, 40),), 20261217))

# Forecast models by the information added to price and volume: the share of investors who show a
# sell color, the share of links that point to them, or both.
const MODELS = ("baseline", "sellers", "links", "both")
const COMPARISONS = ((1, 2), (1, 3), (1, 4), (2, 3), (2, 4))
const SECONDS = (1, 5, 15, 30)

"""
    samplemarkets(cohorts) -> DataFrame

The markets of one sample, sorted by cohort, network type and seed.
"""
function samplemarkets(cohorts)

    keys = DataFrame(cohort=Int[], graph=String[], seed=Int[])
    for (first_seed, n) in cohorts
        for i in 0:(n-1)
            push!(keys, (first_seed, GRAPHS[mod(i, 4)+1], first_seed + i))
        end
    end
    return sort!(keys, [:cohort, :graph, :seed])
end

"""
    marketweights(markets, seed) -> Matrix{Float64}

Resampling weights that average to one per draw, resampling whole markets within cohort and network.
"""
function marketweights(markets::DataFrame, seed::Integer)
    groups = string.(markets.cohort) .* "-" .* markets.graph
    return seedweights(groups, seed) ./ nrow(markets)
end

"""
    readrecords(folder, graph, seed) -> DataFrame

Read one market's minute records and check its identity, prices and volumes.
"""
function readrecords(folder::AbstractString, graph::AbstractString, seed::Integer)

    f = readtable(joinpath(folder, "$graph-$seed.csv.gz"))
    @assert all(f.seed .== seed) && all(f.graph .== graph)
    @assert length(unique(f.prior_close)) == 1 && all(f.price .> 0)
    @assert all(f.purchases .>= 0) && all(f.sales .>= 0)
    return f
end

"""
    checktraining()

Check that ordinary histories simulated more than once are identical in every copy.
"""
function checktraining()

    columns = [:price, :purchases, :sales, :minute, :prior_close]
    for graph in GRAPHS
        for seed in 1701:1740
            common = readrecords(joinpath(STUDY_DIR, "common", "wait-1"), graph, seed)
            visible = readrecords(joinpath(SUPPLEMENT_INPUT, "visible"), graph, seed)
            @assert common[:, columns] == visible[:, columns]
        end
    end
    for market in eachrow(samplemarkets(SAMPLES[1][2]))
        for policy in POLICIES
            series = readrecords(joinpath(STUDY_DIR, "training", policy), market.graph, market.seed)
            forecast = readrecords(joinpath(SUPPLEMENT_INPUT, policy), market.graph, market.seed)
            f = forecast[(forecast.arm .== "background") .& (forecast.observers .== "fixed"), columns]
            @assert f == series[1:180, columns]
        end
    end
    return nothing
end

"""
    neighboreffect(frame, minutes, shares)

Extra volume per minute caused by the report with redrawn neighbors, minus the extra volume with
fixed neighbors. `minutes` is the length of the window and `shares` the shares per order.
"""
function neighboreffect(frame::AbstractDataFrame, minutes::Integer, shares::Integer)

    @assert nrow(frame) == 4 * minutes
    effect = 0
    for (arm, arm_sign) in (("background", -1), ("background_earnings", 1))
        for (observers, observer_sign) in (("fixed", -1), ("sampled", 1))
            rows = frame[(frame.arm .== arm) .& (frame.observers .== observers), :]
            @assert nrow(rows) == minutes
            effect += arm_sign * observer_sign * (sum(rows.purchases) + sum(rows.sales))
        end
    end
    return shares * effect / minutes
end

"""
    conditionoutcomes(graph, seed, condition) -> Vector{Pair{Symbol,Float64}}

Outcomes of one market in one condition: the price gaps at minutes 60, 120 and 180, or the effect
of redrawn neighbors on volume when the next order comes at once or is delayed.
"""
function conditionoutcomes(graph::AbstractString, seed::Integer, condition::AbstractString)

    data = readrecords(joinpath(SUPPLEMENT_INPUT, condition), graph, seed)
    if condition == "delay"

        # The delay acts for the first 15 minutes of recovery. The comparison uses minutes 31 to 120.
        @assert nrow(data) == 4 * (60 + 3 * 120)
        post = data[data.minute .> 60, :]
        @assert all(post.held_seconds[post.schedule .== "normal"] .== 0)
        @assert all(post.held_seconds[(post.schedule .== "temporary") .& (post.minute .> 76)] .== 0)
        late = post[post.minute .> 90, :]
        normal = neighboreffect(late[late.schedule .== "normal", :], 90, 1)
        temporary = neighboreffect(late[late.schedule .== "temporary", :], 90, 1)
        return [:normal => normal, :temporary => temporary, :normal_minus_temporary => normal - temporary]
    end

    # Price gap between the two news arms with fixed neighbors.
    control = data[(data.observers .== "fixed") .& (data.arm .== "background"), :]
    report = data[(data.observers .== "fixed") .& (data.arm .== "background_earnings"), :]
    @assert control.minute == 1:180 && report.minute == 1:180
    outcomes = Pair{Symbol,Float64}[]
    for m in (60, 120, 180)
        push!(outcomes, Symbol("gap_$m") => 100 * (report.price[m] - control.price[m]) / data.prior_close[1])
    end
    if haskey(SHARES_PER_ORDER, condition)
        @assert nrow(data) == 720
        push!(outcomes, :extra_shares => neighboreffect(data[data.minute .> 60, :], 120, SHARES_PER_ORDER[condition]))
    end
    return outcomes
end

"""
    conditioneffects()

Write each condition's outcomes by market, and their means, medians and 95% intervals.
"""
function conditioneffects()

    records = DataFrame()
    for (sample, cohorts, seed) in SAMPLES[1:2]
        markets = samplemarkets(cohorts)
        weights = marketweights(markets, seed)
        conditions = sample == "timing" ? ("delay",) : CONDITIONS
        for condition in conditions
            frame = DataFrame()
            for market in eachrow(markets)
                outcomes = conditionoutcomes(market.graph, market.seed, condition)
                push!(frame, (; graph=market.graph, seed=market.seed, condition, outcomes...))
            end
            writetable(joinpath(SUPPLEMENT_OUTPUT, "paired-$condition.csv"), frame)
            for metric in names(frame)[4:end]
                v = frame[!, metric]
                @assert all(isfinite, v)
                low, high = quantile(weights * v, [0.025, 0.975])
                push!(records, (; condition, metric, n=length(v), mean=mean(v), median=median(v), mean_low=low, mean_high=high))
            end
        end
    end
    writetable(joinpath(SUPPLEMENT_OUTPUT, "control-effects.csv"), records)
    return records
end

"""
    visiblehistory(graph, seed, arm, minutes) -> NamedTuple

What investors could observe at each close from minute 5 on: the price per 100 of the prior close,
five-minute volume, the shares of sellers and of links to sellers (at the close, and averaged over
the minute), and the recent trades. Rows are minutes.
"""
function visiblehistory(graph::AbstractString, seed::Integer, arm::AbstractString, minutes::Integer)

    frame = readrecords(joinpath(SUPPLEMENT_INPUT, "visible"), graph, seed)
    f = frame[(frame.arm .== arm) .& (frame.minute .<= minutes), :]
    @assert f.minute == 1:minutes && all(f.seats .== 512) && length(unique(f.links)) == 1
    @assert all(0 .<= f.sellers .<= f.seats) && all(0 .<= f.sell_links .<= f.links)
    @assert all(f.sellers .<= f.seat_seconds .<= f.sellers .+ 59 .* f.seats)
    @assert all(f.sell_links .<= f.link_seconds .<= f.sell_links .+ 59 .* f.links)

    # Trades in the last 1, 5, 15 and 30 seconds add up toward the minute's total.
    for (side, total) in (("buys", f.purchases), ("sales", f.sales))
        previous = zeros(Int, minutes)
        for s in SECONDS
            recent = f[!, "$(side)_$s"]
            @assert all(recent .>= previous)
            previous = recent
        end
        @assert all(total .>= previous)
    end

    # On the grid every investor has the same number of followers, so both shares must agree.
    if graph == "grid"
        @assert f.sell_links .* f.seats == f.sellers .* f.links
        @assert f.link_seconds .* f.seats == f.seat_seconds .* f.links
    end

    # Drop the first four minutes, which have no complete five-minute volume.
    keep = VOLUME_WINDOW:minutes
    shares = Float64.(f.purchases .+ f.sales)
    volume = [sum(shares[t-VOLUME_WINDOW+1:t]) for t in keep]

    # Trade history: the last four one-minute volumes, five one-minute sales, then trades by second.
    # The five-minute volume already fixes the oldest one-minute volume.
    trades = zeros(length(keep), 17)
    for (row, t) in enumerate(keep)
        for lag in 0:3
            trades[row, lag+1] = shares[t-lag]
        end
        for lag in 0:4
            trades[row, lag+5] = f.sales[t-lag]
        end
        for (j, s) in enumerate(SECONDS)
            trades[row, 9+j] = f[t, "buys_$s"]
            trades[row, 13+j] = f[t, "sales_$s"]
        end
    end
    return (; price=100 .* (f.price[keep] ./ f.prior_close[keep]), volume, trades,
            close=(sellers=(f.sellers./f.seats)[keep], links=(f.sell_links./f.links)[keep]),
            minute_mean=(sellers=(f.seat_seconds./(60 .* f.seats))[keep], links=(f.link_seconds./(60 .* f.links))[keep]))
end

"""
    modelstates(h, window, cuts, model) -> Vector{Int}

State numbers from 0 for each minute of a history. Sellers and links each split the eight price
and volume states at the training median. The model with both splits the seller states by whether
sellers receive more links than their share of investors.
"""
function modelstates(h, window::Symbol, cuts, model::AbstractString)

    states = vec(encodestates(reshape(h.price ./ 100, 1, :), reshape(h.volume, 1, :), cuts.volume))
    sellers = h[window].sellers
    links = h[window].links
    if model == "sellers" || model == "both"
        states = 2 .* states .+ (sellers .> cuts.sellers)
    end
    if model == "links"
        states = 2 .* states .+ (links .> cuts.links)
    end
    if model == "both"
        states = 2 .* states .+ (links .> sellers)
    end
    return states
end

"""
    regressors(h, window, model) -> Matrix{Float64}

Predictors of the volume regression: a constant, price, five-minute volume, the trade history,
and the model's added shares of sellers and links.
"""
function regressors(h, window::Symbol, model::AbstractString)

    sellers = h[window].sellers
    links = h[window].links
    columns = hcat(ones(length(h.price)), h.price, h.volume, h.trades)
    if model == "sellers"
        columns = hcat(columns, sellers)
    elseif model == "links"
        columns = hcat(columns, links)
    elseif model == "both"
        columns = hcat(columns, sellers, links .- sellers)
    end
    return columns
end

"""
    traincuts(training, window) -> NamedTuple

Training medians that separate lower from higher volume, seller share and link share.
"""
function traincuts(training, window::Symbol)
    volume = median(reduce(vcat, [h.volume for h in training]))
    sellers = median(reduce(vcat, [h[window].sellers for h in training]))
    links = median(reduce(vcat, [h[window].links for h in training]))
    return (; volume, sellers, links)
end

"""
    fittransition(training, window, cuts, model) -> (matrix, means, diagnostics)

Fit the 30-minute transition matrix of a model and the mean price of each state.
"""
function fittransition(training, window::Symbol, cuts, model::AbstractString)

    # Keep every training session as its own row, so no transition crosses between markets.
    nstates = Dict("baseline" => 8, "sellers" => 16, "links" => 16, "both" => 32)[model]
    states = permutedims(reduce(hcat, [modelstates(h, window, cuts, model) for h in training]))
    prices = permutedims(reduce(hcat, [h.price for h in training]))
    matrix, departures = transitioncounts(states, nstates, TRANSITION_LAG)
    @assert sum(departures) == length(training) * (size(states, 2) - TRANSITION_LAG)

    # Mean price of the minutes in each state, over the whole session.
    means = [mean(prices[states .== s]) for s in 0:(nstates-1)]

    # Project the mean starting prices onto the slowest mode, as for the paper's eight-state model.
    decomposition = eigen(matrix)
    order = sortperm(abs.(decomposition.values); rev=true)
    @assert isapprox(decomposition.values[order[1]], 1; atol=1e-10)
    factor = secondeigenvalue(matrix)
    starts = prices[:, 1:end-TRANSITION_LAG]
    codes = states[:, 1:end-TRANSITION_LAG]
    start_means = [mean(starts[codes .== s]) for s in 0:(nstates-1)]
    basis = hcat(ones(nstates), real.(decomposition.vectors[:, order[2]]))
    w = sqrt.(departures)
    projection = basis * ((basis .* w) \ (start_means .* w))
    r2 = 1 - sum(departures .* (projection .- start_means) .^ 2) / sum(departures .* (start_means .- mean(starts)) .^ 2)
    diagnostics = (; window=String(window), model, states=nstates, smallest_row=minimum(departures), volume_cut=cuts.volume,
                   seller_cut=cuts.sellers, link_cut=cuts.links, eigenvalue=factor, half_life=halflife(factor),
                   state_mean_r2=r2, next_modulus=abs(decomposition.values[order[3]]))
    return matrix, means, diagnostics
end

"""
    fitvolume(training, window, model) -> Vector{Float64}

Regress shares per minute over the next five minutes on the information at each close.
"""
function fitvolume(training, window::Symbol, model::AbstractString)

    design = reduce(vcat, [regressors(h, window, model)[1:end-5, :] for h in training])
    future = reduce(vcat, [h.volume[6:end] ./ 5 for h in training])
    @assert rank(design) == size(design, 2)
    return design \ future
end

"""
    scorerows(labels, losses, weights) -> DataFrame

Compare the mean absolute errors of pairs of models. A positive improvement means the candidate's
errors are smaller. `losses` has one row per market and one column per model.
"""
function scorerows(labels::NamedTuple, losses::AbstractMatrix, weights::AbstractMatrix)

    @assert all(isfinite, losses)
    rows = DataFrame()
    for (a, b) in COMPARISONS
        difference = losses[:, a] .- losses[:, b]
        low, high = quantile(weights * difference, [0.025, 0.975])
        push!(rows, (; labels..., n=size(losses, 1), reference=MODELS[a], candidate=MODELS[b],
                     reference_mae=mean(losses[:, a]), candidate_mae=mean(losses[:, b]),
                     improvement=mean(difference), improved_pairs=count(>(0), difference), low, high))
    end
    return rows
end

"""
    sellerforecasts(protocol) -> DataFrame

Fit every model on 160 ordinary markets, then score five-minute volume in ordinary trading and
price gaps after the report. Writes the decay rates, the scores and the volume errors by market.
"""
function sellerforecasts(protocol)

    training = [visiblehistory(graph, seed, "background", 390) for graph in GRAPHS for seed in 1701:1740]

    # Fit the decay rates for both ways to measure the seller share, and the forecasts used below.
    rates = DataFrame()
    transitions = Dict{String,Any}()
    cuts = Dict(window => traincuts(training, window) for window in (:minute_mean, :close))
    for window in (:minute_mean, :close)
        for model in MODELS
            matrix, means, diagnostics = fittransition(training, window, cuts[window], model)
            push!(rates, diagnostics)
            if window == :close
                transitions[model] = (matrix, means)
            end
            if model == "baseline"
                frozen = permutedims(reduce(hcat, [Float64.(row) for row in protocol["forecasts"]["common_fit"]["matrix"]]))
                @assert isapprox(matrix, frozen; atol=1e-12) "the eight-state fit differs from the frozen protocol"
            end
        end
    end
    writetable(joinpath(SUPPLEMENT_OUTPUT, "rates.csv"), rates)
    volume_fits = Dict(model => fitvolume(training, :minute_mean, model) for model in MODELS)

    scores = DataFrame()
    by_market = DataFrame()
    for (sample, cohorts, seed) in SAMPLES
        markets = samplemarkets(cohorts)
        weights = marketweights(markets, seed)
        control = [visiblehistory(m.graph, m.seed, "background", 180) for m in eachrow(markets)]

        # Ordinary volume: forecasts from minutes 60 to 175, averaged within each market.
        losses = zeros(nrow(markets), length(MODELS))
        for (i, h) in enumerate(control)
            actual = h.volume[61:end] ./ 5
            @assert length(actual) == 116
            for (j, model) in enumerate(MODELS)
                predicted = regressors(h, :minute_mean, model)[56:end-5, :] * volume_fits[model]
                losses[i, j] = mean(abs.(predicted .- actual))
            end
        end
        labels = (; sample, window="minute_mean", task="ordinary", family="seconds", target="volume", minutes="5")
        append!(scores, scorerows(labels, losses, weights))
        frame = copy(markets)
        for (name, value) in pairs(labels)
            frame[!, name] .= value
        end
        for (j, model) in enumerate(MODELS)
            frame[!, model] = losses[:, j]
        end
        append!(by_market, frame)

        # Price gaps 30 to 120 minutes after the report, from each arm's state at the report's end.
        if sample == "volume_check"
            continue
        end
        report = [visiblehistory(m.graph, m.seed, "background_earnings", 180) for m in eachrow(markets)]
        losses = zeros(nrow(markets), length(MODELS))
        for (j, model) in enumerate(MODELS)
            matrix, means = transitions[model]
            for i in 1:nrow(markets)
                from_control = modelstates(control[i], :close, cuts[:close], model)[56] + 1
                from_report = modelstates(report[i], :close, cuts[:close], model)[56] + 1
                for k in 1:4
                    expected = matrix^k * means
                    actual = report[i].price[56+30k] - control[i].price[56+30k]
                    losses[i, j] += abs(expected[from_report] - expected[from_control] - actual) / 4
                end
            end
        end
        labels = (; sample, window="close", task="report_gap", family="transition", target="price", minutes="30-120")
        append!(scores, scorerows(labels, losses, weights))
    end
    writetable(joinpath(SUPPLEMENT_OUTPUT, "forecast-errors.csv"), scores)
    writetable(joinpath(SUPPLEMENT_OUTPUT, "volume-errors-by-seed.csv"), by_market)
    return scores
end

protocol = readprotocol()
checktraining()
println(conditioneffects())
scores = sellerforecasts(protocol)
println(scores[(scores.reference .== "baseline") .& in.(scores.candidate, Ref(("sellers", "both"))), :])
