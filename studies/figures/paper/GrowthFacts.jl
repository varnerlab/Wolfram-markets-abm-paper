# One-minute growth rates, volume and their dependence within trading sessions.
# Each sample is a matrix with one row per session and one column per minute.

const TRADING_MINUTES_PER_YEAR = 252 * 390
const TRADING_SECONDS_PER_YEAR = 60 * TRADING_MINUTES_PER_YEAR
const MINUTES_PER_SESSION = 390
const ACF_LAGS = (1, 5, 10, 50)

"""
    withinacf(values, lag; day_centered=false)

Autocorrelation at `lag` minutes, using only pairs of minutes from the same session. The values
are centered on the pooled mean of the sample (or on each session's own mean when
`day_centered=true`), and the products are divided by the pooled variance.
"""
function withinacf(values::AbstractMatrix, lag::Integer; day_centered::Bool=false)

    # Center the whole sample, or each session separately.
    if day_centered
        centered = values .- mean(values; dims=2)
    else
        centered = values .- mean(values)
    end
    variance = mean(centered .^ 2)
    if variance == 0 || size(values, 2) <= lag
        return NaN
    end

    # Average the products of minutes `lag` apart within each session.
    products = centered[:, 1:end-lag] .* centered[:, lag+1:end]
    return mean(products) / variance
end

"""
    annualgrowth(prices)

One-minute log growth rates per trading year, one row per session, from minute closing prices.
"""
function annualgrowth(prices::AbstractMatrix)

    @assert all(prices .> 0) && all(isfinite, prices)
    elapsed_years = 60 / TRADING_SECONDS_PER_YEAR  # one minute of trading
    growth = log.(prices[:, 2:end] ./ prices[:, 1:end-1]) ./ elapsed_years

    # Within each session the growth rates add up to the session's log price change.
    total = sum(growth; dims=2) ./ TRADING_MINUTES_PER_YEAR
    @assert isapprox(vec(total), log.(prices[:, end] ./ prices[:, 1]); atol=2e-13)
    return growth
end

"""
    measurefacts(g, v) -> Vector{Pair{String,Float64}}

Summary statistics of one sample of growth rates `g` and volumes `v`, in the study's column order.
"""
function measurefacts(g::AbstractMatrix, v::AbstractMatrix)

    @assert size(v) == size(g) && all(v .>= 0)
    magnitude = abs.(g)
    sd = std(g; corrected=false)

    # Standardize the growth rates to measure the tails.
    if sd > 0
        z = (g .- mean(g)) ./ sd
        kurtosis = mean(z .^ 4) - 3
        tail = 100 * mean(abs.(z) .> 3)
    else
        kurtosis = NaN
        tail = NaN
    end

    # Correlate same-minute volume with the size of the price move.
    if std(v; corrected=false) > 0 && std(magnitude; corrected=false) > 0
        correlation = cor(vec(v), vec(magnitude))
    else
        correlation = NaN
    end

    facts = Pair{String,Float64}["n" => length(g),
                                 "signed1" => withinacf(g, 1),
                                 "signed10" => withinacf(g, 10)]
    for lag in ACF_LAGS
        push!(facts, "abs$lag" => withinacf(magnitude, lag))
    end
    push!(facts, "excess_kurtosis" => kurtosis)
    push!(facts, "tail3_pct" => tail)
    push!(facts, "sd_per_year" => sd)
    push!(facts, "volume_abs_growth" => correlation)
    push!(facts, "volume_acf10" => withinacf(v, 10))
    push!(facts, "abs10_day_centered" => withinacf(magnitude, 10; day_centered=true))
    push!(facts, "zero_growth_pct" => 100 * mean(g .== 0))
    push!(facts, "no_trade_pct" => 100 * mean(v .== 0))
    return facts
end
