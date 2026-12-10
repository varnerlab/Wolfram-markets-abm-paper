# ------------------------------------------------------------------------------------------------ #
# Measures.jl
#
# The measures of the studies: growth rates of a price, the statistics of the growth rates, their
# autocorrelations, and two measures of a price path. A growth rate is the change in the logarithm of
# the price over one step. A day is one vector of growth rates with no gap. A model run is one day,
# passed as `[rates]`. SPY, an exchange-traded fund that tracks the S&P 500 index, is one day per
# trading day. Every moment is a population moment: the sum over all values of all days pooled,
# divided by the number of values. The pilot scripts call these functions on simulated prices and on
# the one-minute prices of SPY. This file is included by `studies/Include.jl`.
#
# Functions:
#
#   growthrates(price)                       the growth rates of a price path
#   daygrowthrates(timestamps, close)        one vector of growth rates per calendar date
#   blocksums(rates, block)                  sums of consecutive blocks of growth rates
#   blockdays(days, block)                   blocksums(...) applied to each day
#   poolmean(days)                           the mean of all values of all days
#   poolvariance(days)                       the variance of all values of all days
#   volatility(days)                         the standard deviation of the growth rates
#   excesskurtosis(days)                     the excess kurtosis of the growth rates
#   zeroshare(days)                          the share of growth rates equal to 0.0
#   tailshare(days, multiple)                the share of growth rates far from the mean
#   hillindex(days, share)                   the Hill tail index of the absolute growth rates
#   pooledautocorrelation(days, lag)         the autocorrelation at one lag, pairs inside one day
#   autocorrelation(x, lag)                  the autocorrelation of one series at one lag
#   stylizedfacts(days)                      the table of statistics of the growth rates
#   isrealistic(facts)                       whether the statistics look like those of a real market
#   factsrow(label, block, facts)            one row of a summary table
#   acftable(days)                           the autocorrelations at lags 1 to 200
#   spydays(path)                            the growth rates of the SPY one-minute prices
#   halfreturnstep(price, level, eventend)   the steps until a price has half returned to a level
#   loglogslope(x, y)                        the slope of a straight line through log y against log x
# ------------------------------------------------------------------------------------------------ #

"""
    growthrates(price::AbstractVector{Float64}) -> Vector{Float64}

Return the growth rates of a price path. A growth rate is the change in the logarithm of the price over one step.

### Arguments
- `price::AbstractVector{Float64}`: the prices in time order.

### Returns
- `Vector{Float64}`: entry `k` is `log(price[k + 1] / price[k])`; the vector has one entry fewer than `price`.

### Example
```julia
growthrates([100.0, 110.0, 99.0])   # [log(1.1), log(0.9)]
```
"""
function growthrates(price::AbstractVector{Float64})::Vector{Float64}

    # allocate one growth rate for each pair of consecutive prices -
    rates = Vector{Float64}(undef, max(length(price) - 1, 0))

    # the growth rate of each pair is the log of the price ratio -
    for k in eachindex(rates)
        rates[k] = log(price[k + 1] / price[k])
    end

    return rates
end

"""
    daygrowthrates(timestamps::Vector{DateTime}, close::Vector{Float64}) -> Vector{Vector{Float64}}

Return the growth rates of a table of bars, one day per calendar date. A bar is one row of the table: the time of the bar and its closing price.

### Arguments
- `timestamps::Vector{DateTime}`: the time of each bar, in time order.
- `close::Vector{Float64}`: the closing price of each bar.

### Returns
- `Vector{Vector{Float64}}`: one vector of growth rates per calendar date. A growth rate joins two consecutive bars of the same date only, so no growth rate spans a night. A date with one bar gives an empty vector.

### Example
```julia
stamps = [DateTime(2025, 1, 2, 9, 30), DateTime(2025, 1, 2, 9, 31), DateTime(2025, 1, 3, 9, 30)]
daygrowthrates(stamps, [100.0, 101.0, 200.0])   # [[log(1.01)], []]
```
"""
function daygrowthrates(timestamps::Vector{DateTime}, close::Vector{Float64})::Vector{Vector{Float64}}

    # the days found so far, and the growth rates of the day in progress -
    days = Vector{Vector{Float64}}()
    current = Float64[]

    # walk the bars in time order -
    for k in eachindex(timestamps)
        if (k == 1)
            # the first bar starts the first day -
            push!(days, current)
        elseif (Date(timestamps[k]) != Date(timestamps[k - 1]))
            # a new date starts a new day -
            current = Float64[]
            push!(days, current)
        else
            # a bar of the same date adds one growth rate to the day in progress -
            push!(current, log(close[k] / close[k - 1]))
        end
    end

    return days
end

"""
    blocksums(rates::Vector{Float64}, block::Int64) -> Vector{Float64}

Return the sums of consecutive blocks of growth rates. The sum of `block` growth rates is the growth rate over `block` steps.

### Arguments
- `rates::Vector{Float64}`: the growth rates of one day.
- `block::Int64`: the number of growth rates in each block.

### Returns
- `Vector{Float64}`: the sum of each block of `block` values. A remainder shorter than `block` is dropped.

### Example
```julia
blocksums([1.0, 2.0, 3.0, 4.0, 5.0], 2)   # [3.0, 7.0]
```
"""
function blocksums(rates::Vector{Float64}, block::Int64)::Vector{Float64}

    # one sum for each complete block -
    count = div(length(rates), block)
    sums = zeros(count)

    # add the values of each block -
    for b in 1:count
        for k in 1:block
            sums[b] += rates[(b - 1) * block + k]
        end
    end

    return sums
end

"""
    blockdays(days::Vector{Vector{Float64}}, block::Int64) -> Vector{Vector{Float64}}

Return the days after the growth rates of each day are summed in blocks.

### Arguments
- `days::Vector{Vector{Float64}}`: one vector of growth rates per day.
- `block::Int64`: the number of growth rates in each block.

### Returns
- `Vector{Vector{Float64}}`: the `blocksums(...)` of each day.

### Example
```julia
blockdays([[1.0, 2.0, 3.0], [4.0, 5.0]], 2)   # [[3.0], [9.0]]
```
"""
function blockdays(days::Vector{Vector{Float64}}, block::Int64)::Vector{Vector{Float64}}

    # sum each day in blocks -
    blocked = Vector{Vector{Float64}}()
    for day in days
        push!(blocked, blocksums(day, block))
    end

    return blocked
end

"""
    poolmean(days::Vector{Vector{Float64}}) -> Float64

Return the mean of all values of all days pooled.

### Arguments
- `days::Vector{Vector{Float64}}`: one vector of growth rates per day.

### Returns
- `Float64`: the sum of all values divided by the number of values; `NaN` when there is no value.

### Example
```julia
poolmean([[1.0, 2.0], [3.0]])   # 2.0
```
"""
function poolmean(days::Vector{Vector{Float64}})::Float64

    # add up every value and count the values -
    total = 0.0
    n = 0
    for day in days
        for x in day
            total += x
            n += 1
        end
    end

    return total / n
end

"""
    poolvariance(days::Vector{Vector{Float64}}) -> Float64

Return the population variance of all values of all days pooled.

### Arguments
- `days::Vector{Vector{Float64}}`: one vector of growth rates per day.

### Returns
- `Float64`: the sum of the squared deviations from `poolmean(days)`, divided by the number of values; `NaN` when there is no value.

### Example
```julia
poolvariance([[-1.0, -1.0], [1.0, 1.0]])   # 1.0
```
"""
function poolvariance(days::Vector{Vector{Float64}})::Float64

    # the mean of the pooled values -
    center = poolmean(days)

    # add up the squared deviations and count the values -
    total = 0.0
    n = 0
    for day in days
        for x in day
            total += (x - center)^2
            n += 1
        end
    end

    return total / n
end

"""
    volatility(days::Vector{Vector{Float64}}) -> Float64

Return the volatility: the square root of the population variance of all growth rates of all days pooled.

### Arguments
- `days::Vector{Vector{Float64}}`: one vector of growth rates per day.

### Returns
- `Float64`: the square root `sqrt(poolvariance(days))`.

### Example
```julia
volatility([[-1.0, -1.0], [1.0, 1.0]])   # 1.0
```
"""
function volatility(days::Vector{Vector{Float64}})::Float64

    # the square root of the population variance of the pooled growth rates -
    return sqrt(poolvariance(days))
end

"""
    excesskurtosis(days::Vector{Vector{Float64}}) -> Float64

Return the excess kurtosis of all growth rates of all days pooled. The excess kurtosis is the fourth central moment divided by the squared variance, minus 3; a normal distribution has excess kurtosis 0, and heavy tails give a positive value.

### Arguments
- `days::Vector{Vector{Float64}}`: one vector of growth rates per day.

### Returns
- `Float64`: the excess kurtosis; `NaN` when the variance is `0.0`.

### Example
```julia
excesskurtosis([[-1.0, -1.0, 1.0, 1.0]])   # -2.0
```
"""
function excesskurtosis(days::Vector{Vector{Float64}})::Float64

    # the mean and the variance of the pooled values -
    center = poolmean(days)
    variance = poolvariance(days)

    # add up the fourth powers of the deviations and count the values -
    total = 0.0
    n = 0
    for day in days
        for x in day
            total += (x - center)^4
            n += 1
        end
    end

    # the fourth central moment over the squared variance, minus 3 -
    return (total / n) / variance^2 - 3.0
end

"""
    zeroshare(days::Vector{Vector{Float64}}) -> Float64

Return the share of growth rates equal to `0.0`, which is the share of steps in which the price does not move.

### Arguments
- `days::Vector{Vector{Float64}}`: one vector of growth rates per day.

### Returns
- `Float64`: the number of values equal to `0.0` divided by the number of values.

### Example
```julia
zeroshare([[0.0, 1.0], [0.0, -1.0]])   # 0.5
```
"""
function zeroshare(days::Vector{Vector{Float64}})::Float64

    # count the zeros and the values -
    zeros_found = 0
    n = 0
    for day in days
        for x in day
            if (x == 0.0)
                zeros_found += 1
            end
            n += 1
        end
    end

    return zeros_found / n
end

"""
    tailshare(days::Vector{Vector{Float64}}, multiple::Float64) -> Float64

Return the share of growth rates farther than `multiple` volatilities from the mean.

### Arguments
- `days::Vector{Vector{Float64}}`: one vector of growth rates per day.
- `multiple::Float64`: the distance from the mean, in volatilities.

### Returns
- `Float64`: the share of values `x` with `abs(x - mean) > multiple * volatility`, where the mean is `poolmean(days)` and the volatility is `volatility(days)`.

### Example
```julia
tailshare([vcat(zeros(98), [10.0, -10.0])], 3.0)   # 0.02
```
"""
function tailshare(days::Vector{Vector{Float64}}, multiple::Float64)::Float64

    # the mean and the volatility of the pooled values -
    center = poolmean(days)
    distance = multiple * volatility(days)

    # count the values farther than this distance from the mean -
    far = 0
    n = 0
    for day in days
        for x in day
            if (abs(x - center) > distance)
                far += 1
            end
            n += 1
        end
    end

    return far / n
end

"""
    hillindex(days::Vector{Vector{Float64}}, share::Float64) -> Float64

Return the Hill tail index of the absolute growth rates. The Hill tail index measures how fast the tail of a distribution falls: a smaller value means a heavier tail.

### Arguments
- `days::Vector{Vector{Float64}}`: one vector of growth rates per day.
- `share::Float64`: the share of the largest absolute values that forms the tail.

### Returns
- `Float64`: with the absolute values of all days sorted from largest to smallest as `x`, `n = length(x)`, and `m = ceil(Int, share * n)`, the value `m / sum(log(x[i] / x[m + 1]) for i in 1:m)`. The value is `NaN` when `m + 1 > n` or `x[m + 1] == 0.0`. The value is `Inf` when the `m` largest absolute values all equal `x[m + 1]`, because every log ratio of the sum is then 0.

### Example
```julia
hillindex([[8.0, -4.0, 2.0, -1.0]], 0.5)   # 2 / (3 * log(2))
```
"""
function hillindex(days::Vector{Vector{Float64}}, share::Float64)::Float64

    # collect the absolute values of all days -
    x = Float64[]
    for day in days
        for value in day
            push!(x, abs(value))
        end
    end

    # sort from largest to smallest and size the tail -
    sort!(x; rev = true)
    n = length(x)
    m = ceil(Int, share * n)

    # no threshold value, or a threshold of zero, gives no index -
    if (m + 1 > n)
        return NaN
    end
    if (x[m + 1] == 0.0)
        return NaN
    end

    # add up the log ratios of the tail values to the threshold value -
    total = 0.0
    for i in 1:m
        total += log(x[i] / x[m + 1])
    end

    return m / total
end

"""
    pooledautocorrelation(days::Vector{Vector{Float64}}, lag::Int64; absolute::Bool = false) -> Float64

Return the autocorrelation of the growth rates at one lag. The autocorrelation at lag `lag` is the mean product of two deviations from the mean, taken `lag` steps apart, divided by the variance.

### Arguments
- `days::Vector{Vector{Float64}}`: one vector of growth rates per day.
- `lag::Int64`: the number of steps between the two values of a pair.
- `absolute::Bool`: when `true`, each value is replaced by its absolute value before the statistic is computed; the default is `false`.

### Returns
- `Float64`: the mean, over every pair `(t, t + lag)` with both indices inside the same day, of `(x[t] - mean) * (x[t + lag] - mean)`, divided by the variance. The mean and the variance are pooled over all values of all days. The value is `NaN` when there is no pair or the variance is `0.0`.

### Example
```julia
pooledautocorrelation([[1.0, -1.0, 1.0, -1.0]], 1)   # -1.0
```
"""
function pooledautocorrelation(days::Vector{Vector{Float64}}, lag::Int64; absolute::Bool = false)::Float64

    # the values to use, absolute values when asked -
    values = Vector{Vector{Float64}}()
    for day in days
        if (absolute == true)
            push!(values, abs.(day))
        else
            push!(values, day)
        end
    end

    # the mean and the variance of the pooled values -
    center = poolmean(values)
    variance = poolvariance(values)

    # add up the products of the deviations of every pair inside one day -
    total = 0.0
    pairs = 0
    for day in values
        for t in 1:(length(day) - lag)
            total += (day[t] - center) * (day[t + lag] - center)
            pairs += 1
        end
    end

    # no pair, or no variance, gives no autocorrelation -
    if (pairs == 0 || variance == 0.0)
        return NaN
    end

    return (total / pairs) / variance
end

"""
    autocorrelation(x::AbstractVector{Float64}, lag::Int64) -> Float64

Return the autocorrelation of one series at one lag. The series is one day, so the function is `pooledautocorrelation(...)` for one day.

### Arguments
- `x::AbstractVector{Float64}`: the series.
- `lag::Int64`: the number of steps between the two values of a pair.

### Returns
- `Float64`: the value of `pooledautocorrelation([x], lag)`; `NaN` when there is no pair or the variance is `0.0`.

### Example
```julia
autocorrelation([1.0, -1.0, 1.0, -1.0], 1)   # -1.0
```
"""
function autocorrelation(x::AbstractVector{Float64}, lag::Int64)::Float64

    # the pooled autocorrelation of the series as one day -
    return pooledautocorrelation([Vector{Float64}(x)], lag)
end

"""
    stylizedfacts(days::Vector{Vector{Float64}}; block::Int64 = 1) -> NamedTuple

Return the statistics of the growth rates that describe a market: the stylized facts. The growth rates are first summed in blocks of `block` values with `blockdays(...)`.

### Arguments
- `days::Vector{Vector{Float64}}`: one vector of growth rates per day.
- `block::Int64`: the number of growth rates in each block; the default is `1`.

### Returns
- `NamedTuple`: the fields `n`, the number of values after blocking; `volatility`; `kurtosis`, the excess kurtosis; `tail3` and `tail5`, the `tailshare(...)` at 3 and 5 volatilities; `hill`, the `hillindex(...)` at share `0.01`; `zeros`, the `zeroshare(...)`; `acf1`, the autocorrelation of the growth rates at lag 1; `acfmax`, the largest absolute autocorrelation of the growth rates at lags 2 to 20, which is `NaN` when any of these autocorrelations is `NaN`; and `absacf1`, `absacf10`, `absacf50`, `absacf100`, the autocorrelations of the absolute growth rates at lags 1, 10, 50, and 100.

### Example
```julia
facts = stylizedfacts([randn(Xoshiro(1), 1000)]; block = 10);
facts.n   # 100
```
"""
function stylizedfacts(days::Vector{Vector{Float64}}; block::Int64 = 1)::NamedTuple

    # sum the growth rates in blocks -
    blocked = blockdays(days, block)

    # the number of values after blocking -
    n = 0
    for day in blocked
        n += length(day)
    end

    # the largest absolute autocorrelation at lags 2 to 20, NaN when any of them is NaN -
    acfmax = 0.0
    for lag in 2:20
        r = pooledautocorrelation(blocked, lag)
        if (isnan(r))
            acfmax = NaN
        elseif (isnan(acfmax) == false && abs(r) > acfmax)
            acfmax = abs(r)
        end
    end

    # collect the statistics -
    return (n = n, volatility = volatility(blocked), kurtosis = excesskurtosis(blocked),
        tail3 = tailshare(blocked, 3.0), tail5 = tailshare(blocked, 5.0), hill = hillindex(blocked, 0.01),
        zeros = zeroshare(blocked), acf1 = pooledautocorrelation(blocked, 1), acfmax = acfmax,
        absacf1 = pooledautocorrelation(blocked, 1; absolute = true),
        absacf10 = pooledautocorrelation(blocked, 10; absolute = true),
        absacf50 = pooledautocorrelation(blocked, 50; absolute = true),
        absacf100 = pooledautocorrelation(blocked, 100; absolute = true))
end

"""
    isrealistic(facts::NamedTuple) -> Bool

Return whether the statistics of the growth rates look like those of a real market: heavy tails, no autocorrelation of the growth rates, lasting autocorrelation of the absolute growth rates, and few steps without a price move.

### Arguments
- `facts::NamedTuple`: the result of `stylizedfacts(...)`.

### Returns
- `Bool`: the value `true` when `facts.kurtosis > 1.0`, `facts.acfmax < 0.05`, `facts.absacf10 > 0.05`, `facts.absacf50 > 0.0`, and `facts.zeros < 0.10` all hold. A `NaN` in any of the five fields makes the result `false`.

### Example
```julia
isrealistic(stylizedfacts([fill(0.0, 1000)]))   # false
```
"""
function isrealistic(facts::NamedTuple)::Bool

    # a comparison with NaN is false, so a NaN in any field gives false -
    if (facts.kurtosis > 1.0 && facts.acfmax < 0.05 && facts.absacf10 > 0.05 && facts.absacf50 > 0.0 && facts.zeros < 0.10)
        return true
    else
        return false
    end
end

"""
    factsrow(label::String, block::Int64, facts::NamedTuple) -> NamedTuple

Return one row of a summary table of statistics.

### Arguments
- `label::String`: the name of the market or the setting that the row describes.
- `block::Int64`: the block size that `stylizedfacts(...)` used.
- `facts::NamedTuple`: the result of `stylizedfacts(...)`.

### Returns
- `NamedTuple`: the fields `label` and `block`, then every field of `facts` in order, then `realistic`, the value of `isrealistic(facts)`.

### Example
```julia
facts = stylizedfacts([randn(Xoshiro(1), 1000)]);
factsrow("normal", 1, facts).realistic   # false
```
"""
function factsrow(label::String, block::Int64, facts::NamedTuple)::NamedTuple

    # the label and the block, then the statistics, then whether the statistics look like those of a real market -
    return merge((label = label, block = block), facts, (realistic = isrealistic(facts),))
end

"""
    acftable(days::Vector{Vector{Float64}}; lags = 1:200) -> DataFrame

Return the autocorrelations of the growth rates and of the absolute growth rates at each lag.

### Arguments
- `days::Vector{Vector{Float64}}`: one vector of growth rates per day.
- `lags`: the lags to compute; the default is `1:200`.

### Returns
- `DataFrame`: one row per lag, with the columns `lag`, `acf`, the `pooledautocorrelation(...)` of the growth rates, and `absacf`, the `pooledautocorrelation(...)` of the absolute growth rates.

### Example
```julia
nrow(acftable([randn(Xoshiro(1), 1000)]; lags = 1:5))   # 5
```
"""
function acftable(days::Vector{Vector{Float64}}; lags = 1:200)::DataFrame

    # one row for each lag -
    table = DataFrame(lag = Int64[], acf = Float64[], absacf = Float64[])
    for lag in lags
        push!(table, (lag, pooledautocorrelation(days, lag), pooledautocorrelation(days, lag; absolute = true)))
    end

    return table
end

"""
    spydays(path::String) -> Vector{Vector{Float64}}

Return the growth rates of the one-minute prices of SPY, an exchange-traded fund that tracks the S&P 500 index, one day per trading day.

### Arguments
- `path::String`: the path of the JLD2 file of one-minute bars. The file holds a `DataFrame` with the columns `timestamp` and `close` under the key `dataset`.

### Returns
- `Vector{Vector{Float64}}`: the growth rates of each trading day, `daygrowthrates(dataset.timestamp, dataset.close)`.

### Example
```julia
days = spydays(ENV["SPY_ONE_MINUTE_FILE"]);
```

### Throws
- `ArgumentError`: when `path` is empty or names no file, and the message then shows the full setting,
  `SPY_ONE_MINUTE_FILE=/path/to/SPY-OHLCV-1-min-2025-2026.jld2`; or when the table under the key `dataset` lacks the
  column `timestamp` or the column `close`.
- `KeyError`: when the file holds no object under the key `dataset`.
- `FieldError`: when the object under the key `dataset` is not a table.
- `JLD2.InvalidDataException` or `EOFError`: when the file is not a JLD2 file; which of the two errors JLD2 throws
  depends on the length of the file.
"""
function spydays(path::String)::Vector{Vector{Float64}}

    # an empty path or a missing file is an error -
    if (path == "" || isfile(path) == false)
        throw(ArgumentError("The SPY one-minute file was not found. Set the environment variable, for example SPY_ONE_MINUTE_FILE=/path/to/SPY-OHLCV-1-min-2025-2026.jld2"))
    end

    # read the table of bars, and close the file -
    file = jldopen(path, "r")
    dataset = file["dataset"]
    close(file)

    return daygrowthrates(dataset.timestamp, dataset.close)
end

"""
    halfreturnstep(price::AbstractVector{Float64}, level::Float64, eventend::Int64) -> Union{Missing, Int64}

Return the number of steps after an event until the price has returned half of the way to a level.

### Arguments
- `price::AbstractVector{Float64}`: the prices in time order.
- `level::Float64`: the level that the price returns to.
- `eventend::Int64`: the index of the last entry of the event.

### Returns
- `Union{Missing, Int64}`: the number of steps `k - eventend` for the first entry `k > eventend` with `abs(price[k] - level) <= 0.5 * abs(price[eventend] - level)`; `missing` when no entry qualifies.

### Example
```julia
halfreturnstep([100.0, 100.0, 50.0, 60.0, 70.0, 76.0, 90.0], 100.0, 3)   # 3
```
"""
function halfreturnstep(price::AbstractVector{Float64}, level::Float64, eventend::Int64)::Union{Missing, Int64}

    # the distance from the level that counts as a half return -
    half = 0.5 * abs(price[eventend] - level)

    # the first entry after the event that is this close to the level -
    for k in (eventend + 1):length(price)
        if (abs(price[k] - level) <= half)
            return k - eventend
        end
    end

    return missing
end

"""
    loglogslope(x::Vector{Float64}, y::Vector{Float64}) -> Float64

Return the least-squares slope of the logarithm of `y` against the logarithm of `x`. The slope is the exponent of a power law `y = c * x^slope`.

### Arguments
- `x::Vector{Float64}`: the positive values on the horizontal axis.
- `y::Vector{Float64}`: the positive values on the vertical axis, one for each value of `x`.

### Returns
- `Float64`: the slope of the least-squares line through the points `(log(x[i]), log(y[i]))`.

### Example
```julia
loglogslope([1.0, 2.0, 4.0], [8.0, 4.0, 2.0])   # -1.0
```
"""
function loglogslope(x::Vector{Float64}, y::Vector{Float64})::Float64

    # the means of the logarithms -
    lx = log.(x)
    ly = log.(y)
    mx = sum(lx) / length(lx)
    my = sum(ly) / length(ly)

    # the covariance over the variance of the logarithms -
    cross = 0.0
    spread = 0.0
    for i in eachindex(lx)
        cross += (lx[i] - mx) * (ly[i] - my)
        spread += (lx[i] - mx)^2
    end

    return cross / spread
end
