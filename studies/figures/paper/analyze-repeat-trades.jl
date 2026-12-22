# Measure how much of the other net trading rapid repeats cancelled, and the recovery without replacing
# investors who run out of cash or shares. Run ../repeat-trade-flows.jl and analyze-policy-timing.jl first.
# Writes analysis/repeat-trades.csv, analysis/repeat-orders.csv and analysis/no-replacement.csv.
include(joinpath(@__DIR__, "PaperCommon.jl"))

const FLOW_FILE = joinpath(STUDY_DIR, "repeat-trade-flows.csv.gz")

# Periods of the comparison: phase, first and last minute, and label. Minute 60 is the end of the report.
const PERIODS = (("report", 1, 60, "report"), ("report", 1, 40, "report, first 40 minutes"),
                 ("report", 41, 60, "report, last 20 minutes"), ("recovery", 61, 120, "recovery, first hour"),
                 ("recovery", 61, 180, "recovery, two hours"))

"""
    interval(draws) -> (low, high)

The 95% percentile interval of a vector of bootstrap draws.
"""
function interval(draws::AbstractVector)
    return quantile(draws, 0.025), quantile(draws, 0.975)
end

"""
    netsales(flows, markets, phase, policy, first_minute, last_minute) -> (other, repeats)

Extra net sales to dealers in each market: sales minus purchases with the report, minus the same
quantity in the control. The first vector covers the other trades and the second the rapid repeats.
"""
function netsales(flows::DataFrame, markets::DataFrame, phase, policy, first_minute, last_minute)

    position = Dict(seed => i for (i, seed) in enumerate(markets.seed))
    other = zeros(nrow(markets))
    repeats = zeros(nrow(markets))
    for r in eachrow(flows)
        if r.phase != phase || r.policy != policy || r.minute < first_minute || r.minute > last_minute
            continue
        end

        # Add the market with the report and subtract its control.
        sign = r.arm == "background_earnings" ? 1 : -1
        rapid = r.repeat_sales - r.repeat_purchases
        i = position[r.seed]
        repeats[i] += sign * rapid
        other[i] += sign * (r.sales - r.purchases - rapid)
    end
    return other, repeats
end

"""
    repeattable(flows, markets, weights) -> DataFrame

Mean extra net sales per market by period and policy, and the percentage of the other net trading
that rapid repeats cancelled.
"""
function repeattable(flows::DataFrame, markets::DataFrame, weights::Matrix{Float64})

    n = nrow(markets)
    rows = NamedTuple[]
    for (phase, first_minute, last_minute, period) in PERIODS
        for policy in PLOT_POLICIES
            other, repeats = netsales(flows, markets, phase, policy, first_minute, last_minute)
            other_draws = weights * other ./ n
            repeat_draws = weights * repeats ./ n
            other_low, other_high = interval(other_draws)
            repeats_low, repeats_high = interval(repeat_draws)

            # Rapid repeats cancel other trades when the two net flows have opposite signs.
            cancelled = -100 * mean(repeats) / mean(other)
            low, high = interval(-100 .* repeat_draws ./ other_draws)
            push!(rows, (; period, policy, other=mean(other), other_low, other_high, repeats=mean(repeats),
                repeats_low, repeats_high, total=mean(other) + mean(repeats), cancelled, cancelled_low=low,
                cancelled_high=high))
        end
    end
    return DataFrame(rows)
end

"""
    ordertable(flows) -> DataFrame

Repeat orders to buy and to sell, and the percentage of each that filled, in the markets that received
the report. An order submitted in the last seconds of a period can fill in the next one.
"""
function ordertable(flows::DataFrame)

    rows = NamedTuple[]
    for (phase, first_minute, last_minute, period) in PERIODS
        for policy in ("reference", "reverse")
            keep = (flows.phase .== phase) .& (flows.policy .== policy) .& (flows.arm .== "background_earnings") .&
                   (flows.minute .>= first_minute) .& (flows.minute .<= last_minute)
            f = flows[keep, :]
            buys, sells = sum(f.repeat_buy_orders), sum(f.repeat_sell_orders)
            push!(rows, (; period, policy, buy_orders=buys / 200, sell_orders=sells / 200,
                sell_share=100 * sells / (buys + sells), buys_filled=100 * sum(f.repeat_purchases) / buys,
                sells_filled=100 * sum(f.repeat_sales) / sells))
        end
    end
    return DataFrame(rows)
end

"""
    waitingtimes(flows, markets, phase, policy) -> (minutes, unconfirmed)

Minutes until the price gap has closed by half for five closes in a row, with 120 for a pair still
waiting. A pair without a shortfall at the end of the report gets `NaN`.
"""
function waitingtimes(flows::DataFrame, markets::DataFrame, phase, policy)

    position = Dict(seed => i for (i, seed) in enumerate(markets.seed))
    start = zeros(nrow(markets))
    gaps = zeros(nrow(markets), 120)
    for r in eachrow(flows)
        sign = r.arm == "background_earnings" ? 1 : -1
        price = sign * 100 * r.price / r.prior_close
        if r.phase == "report" && r.policy == "reference" && r.minute == 60
            start[position[r.seed]] += price
        elseif r.phase == phase && r.policy == policy
            gaps[position[r.seed], r.minute-60] += price
        end
    end

    minutes = fill(NaN, nrow(markets))
    unconfirmed = fill(NaN, nrow(markets))
    for i in 1:nrow(markets)
        if start[i] >= 0
            continue
        end
        minutes[i] = 120
        unconfirmed[i] = 1
        streak = 0
        for t in 1:120
            if gaps[i, t] >= start[i] / 2
                streak += 1
            else
                streak = 0
            end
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
    waitrow(phase, label, values, unconfirmed, weights) -> NamedTuple

The mean of the finite `values`, its interval and the number of pairs still waiting at two hours.
"""
function waitrow(phase, label, values::Vector{Float64}, unconfirmed, weights::Matrix{Float64})

    kept = isfinite.(values)
    draws = weights[:, kept] * values[kept] ./ vec(sum(weights[:, kept]; dims=2))
    low, high = interval(draws)
    return (; phase, row=label, pairs=count(kept), minutes=mean(values[kept]), low, high, unconfirmed)
end

"""
    replacementtable(flows, markets, weights) -> DataFrame

Mean waits with and without the replacement of investors, and their paired differences.
"""
function replacementtable(flows::DataFrame, markets::DataFrame, weights::Matrix{Float64})

    rows = NamedTuple[]
    for phase in ("recovery", "no_replacement")
        waits = Dict{String,Vector{Float64}}()
        for policy in PLOT_POLICIES
            minutes, unconfirmed = waitingtimes(flows, markets, phase, policy)
            waits[policy] = minutes
            push!(rows, waitrow(phase, policy, minutes, sum(filter(isfinite, unconfirmed)), weights))
        end
        for (slow, fast) in (("reference", "neutral"), ("reverse", "reference"), ("reverse", "neutral"))
            push!(rows, waitrow(phase, "$slow minus $fast", waits[slow] - waits[fast], NaN, weights))
        end
    end
    return DataFrame(rows)
end

"""
    replacedinvestors(flows) -> DataFrame

Mean number of investors replaced per market in the two hours after the report.
"""
function replacedinvestors(flows::DataFrame)
    recovery = flows[flows.phase .== "recovery", :]
    totals = combine(groupby(recovery, [:arm, :policy, :seed]), :replaced => sum => :replaced)
    return combine(groupby(totals, [:arm, :policy]), :replaced => mean => :replaced)
end

if abspath(PROGRAM_FILE) == @__FILE__
    protocol = readprotocol()
    markets = studymarkets(protocol)
    flows = readtable(FLOW_FILE)
    @assert nrow(flows) == 200 * 2 * (3 * 60 + 6 * 120)

    # The same bootstrap samples as the main analysis give the same intervals for the same comparisons.
    weights = seedweights(markets.graph, protocol["protocol"]["bootstrap_seed"])
    repeats = repeattable(flows, markets, weights)
    waits = replacementtable(flows, markets, weights)

    # The waits with replacement and their intervals must equal those of the main analysis.
    saved = readtable(joinpath(ANALYSIS_DIR, "estimates.csv"))
    for policy in PLOT_POLICIES
        main = only(eachrow(saved[(saved.phase .== "recovery") .& (saved.metric .== "waiting_minutes") .&
                                  (saved.policy .== policy) .& (saved.observers .== "fixed"), :]))
        again = only(eachrow(waits[(waits.phase .== "recovery") .& (waits.row .== policy), :]))
        @assert isapprox(main.mean, again.minutes; atol=1e-9) "the wait under $policy differs from the main analysis"
        @assert isapprox(main.lower, again.low; atol=1e-9) && isapprox(main.upper, again.high; atol=1e-9)
    end

    writetable(joinpath(ANALYSIS_DIR, "repeat-trades.csv"), repeats)
    writetable(joinpath(ANALYSIS_DIR, "no-replacement.csv"), waits)
    orders = ordertable(flows)
    writetable(joinpath(ANALYSIS_DIR, "repeat-orders.csv"), orders)
    show(orders; allrows=true, allcols=true)
    println()
    show(repeats; allrows=true, allcols=true)
    println()
    show(waits; allrows=true, allcols=true)
    println()
    show(replacedinvestors(flows); allrows=true)
    println()
end
