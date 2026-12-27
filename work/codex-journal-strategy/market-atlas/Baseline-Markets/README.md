# Balanced baseline markets

This collection covers 2,048 independent starts across four populations. Each size has 128 starts for each of four combinations of social network and investor policy. This design fixes the attempt counts in advance. The earlier 864 exploratory starts are separate.

Open `Library.html` in a browser. The price and statistics for a market come from the same six sessions. The charts are embedded and work offline. Keep the `paths` directory beside the reader to download individual records. A market’s start number is its random seed. Use that number to find the matching row in `markets.csv`.

## Choose markets

- `markets.csv` has one row per numerical pass. The `path` column points to the compressed minute data, relative to this folder.
- `reviewed.csv` records which price histories have passed separate visual inspection for the reader. The numerical counts do not depend on the inspection.
- `attempts.csv` contains the same statistics for every attempt. It includes all failures.
- `rates.csv` reports the observed yield by population, approximate 95% Wilson intervals and elapsed batch times. `settings.csv` breaks the counts down by network and policy bias. `timings.csv` records worker counts and reused trajectories for each batch. The numerical throughput in `worker-rates.csv` excludes export and visual inspection. Two extra workers ran a separate intervention pilot during part of the study.

For an example of market behavior that passes the checks, draw from `markets.csv`. For the chance of passing, use every attempt at the setting of interest. Drawing uniformly from the qualifying set gives greater weight to sizes and policies with more qualifying histories. For an equal comparison, select the same number of distinct starts from each group. Network and social bias vary together across the four combinations. Comparing these settings alone cannot isolate a network effect.

## Read a history in Julia

Run this code from the folder containing `markets.csv`, with CSV.jl, DataFrames.jl and Random available. It selects up to ten qualifying markets at 131,072 investors without repeating a start.

```julia
using CSV, DataFrames # read the index and compressed minute files
using Random # reproducible sampling without replacement

# Select the desired population and count the distinct qualifying starts.
index = CSV.read("markets.csv", DataFrame)
pool = filter(:population => ==(131072), index)
@assert allunique(pool.seed) && !isempty(pool)

# Draw a random subset without replacement and load its six-session histories.
order = randperm(Xoshiro(20261225), nrow(pool))
selected = pool[order[1:min(10, end)], :]
markets = [CSV.read(path, DataFrame) for path in selected.path]
```

## Read the columns

Each market has 2,340 one-minute closes, organized into six sessions of 390 minutes. `minute` counts from 1 to 2,340. `session` and `minute_in_session` give the trading clock. `price` is the last transaction price at the minute boundary. The model advances by 1/60 minute.

The continuously compounded growth rate is gⱼ = ln(Pⱼ / Pⱼ₋₁) / Δt, where P is the closing price and Δt is one minute. `g_per_minute` gives g and `g_pct_per_minute` gives 100 g. The first row of each session has a blank growth rate. Use the other 2,334 observations. Preserve the session boundaries when calculating autocorrelations.

`purchases` and `sales` count executed one-share trades from the investors’ perspective. Their sum is trading volume. `buys` and `sells` count new orders. `trading` counts distinct seats with an execution during that minute. `covered` is cumulative over the six sessions. A seat can change occupants. `strong` counts the seconds of strong public news in the minute. `entries` counts replacement investors. Other columns preserve the simulator’s detailed trading counters.

The field `case_index` identifies a start within its population. The catalog gives `population` across two exchanges, `limit` for seats that can consult neighbors, `graph` for the network and `social` for the bias in decision policies. A value of −0.75 indicates a bias toward opposing neighbors, and zero indicates no average bias. All investors can trade. The probability of acting directly on a headline is scaled by `budget / population` with `budget` fixed at 512. The two dealers each start with `inventory` shares and matching cash. The field `width` is the standard deviation of the log fraction offered before caps and rounding.

## Qualification

The seven digits of `mask` in `attempts.csv` indicate the outcomes of the following checks in order. Read the field as text to retain leading zeros. When reading with CSV.jl, pass `types=Dict(:mask=>String)`. One means the statistic was within the original unrounded limits.

| Field | Quantity |
|---|---|
| `excess_kurtosis` | Excess kurtosis of one-minute growth rates |
| `signed1` | Autocorrelation of signed growth rates at one minute |
| `abs1` | Autocorrelation of absolute growth rates at one minute |
| `abs10` | Autocorrelation of absolute growth rates at ten minutes |
| `abs50` | Autocorrelation of absolute growth rates at 50 minutes |
| `signed_rmse` | Root mean square error of the signed curve at lags 1–50 |
| `abs_rmse` | Root mean square error of the absolute curve at lags 1–50 |

The five scalar intervals are the 10th to 90th percentiles across 136 overlapping six-session windows of SPY. Both curve errors compare against the pointwise SPY median. Their upper bounds are approximately 0.03596 and 0.08438. A qualifying record must pass all seven checks on its own. All comparisons use one-minute growth rates.

The standard deviation `sd` is in percent per minute. Its magnitude, the price level and trading volume are unconstrained. These simulations have much larger price fluctuations than SPY. A numerical pass establishes agreement with the specified checks only.
