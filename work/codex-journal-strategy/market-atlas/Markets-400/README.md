# 400 qualified markets

Open [Library.html](Library.html) in a browser. Choose a population and a network to browse 25 markets. Each view shows the six sessions used for the price plot and all growth rate statistics. Expand the session view for a closer look. The charts work offline. Keep the `paths` folder alongside the viewer for downloads.

## Which markets are included?

| Investors across two exchanges | Seats that can consult neighbors | Markets |
|---:|---:|---:|
| 8,192 | 5,792 | 100 |
| 32,768 | 16,384 | 100 |
| 131,072 | 16,384 | 100 |
| 524,288 | 32,770 | 100 |

At each size there are 25 grid, 25 preferential attachment, 25 small-world and 25 random networks. Grid and preferential attachment use a contrarian policy bias (J = −0.75). Small-world and random use neutral policies on average (J = 0). Comparisons across these two pairs change both network and policy bias. The fraction of seats with neighbor access also varies with size.

We selected 253 markets from the balanced baseline, 91 from earlier exploration and 56 from targeted simulations, filling each group in that order. Within a source and group, `case_index` records the planned order. The supplement used batches of eight at the largest unfinished population, assigning more starts to networks with larger gaps. The final batch for a group can contain surplus passes. The selection rule uses planned order, regardless of finishing time. Visual review checks the selected paths separately.

The collection describes markets that satisfy the screen. To estimate how often a simulated market qualifies, use the 2,048 fixed baseline attempts, with 128 per network at each size. The supplemental run stopped when every group was full. Agreement on the selected six sessions does not establish agreement on future sessions.

## Read a market in Julia

Run this example in the folder containing `markets.csv`. The start number in the viewer is the `seed` shared by the index, the attempt record and the minute file name.

```julia
using CSV, DataFrames # read the index and the compressed minute files

# Select 25 distinct starts with the same population and network.
index = CSV.read("markets.csv", DataFrame; types=Dict(:mask=>String))
group = filter(r -> r.population == 524288 && r.graph == "random", index)
@assert nrow(group) == 25 && allunique(group.seed) && all(group.accepted)

# Load the first market and check the six session boundaries.
data = CSV.read(first(group.path), DataFrame)
@assert nrow(data) == 2340 && findall(ismissing, data.g_per_minute) == collect(1:390:2340)
growth = reshape(collect(skipmissing(data.g_per_minute)), 389, 6) # one session per column
```

The simulator advances one second (1/60 minute) at a time. Each history has 57,400 warm-up steps followed by six measured sessions of 390 minutes. Each `price` is the last transaction price as of the minute close. The clock uses `session`, `minute_in_session` and the cumulative `minute`.

The continuously compounded growth rate between consecutive closes in a session is gⱼ = ln(Pⱼ / Pⱼ₋₁) / Δt with Δt = 1 minute. The columns `g_per_minute` and `g_pct_per_minute` report g and 100g. The first close of each session has no growth rate. This leaves 2,334 observations per market. Each autocorrelation uses the pooled mean and variance of the series and only pairs within a session.

In each minute, `purchases` plus `sales` gives executed one-share trades from the investors’ perspective. The columns `buys` and `sells` count new orders. The number of seats with an execution is `trading` for the minute and `covered` cumulatively. A seat can change occupants. The column `entries` counts replacements. In the index, `volume` is average trades per minute and `sd` is the population standard deviation of growth rates in percent per minute.

## What qualifies?

Read `mask` as text to retain leading zeros. Each digit indicates a pass (1) or a miss (0) in the order below. Every selected market has seven ones.

| Position | Column | One-minute growth rate statistic |
|---:|---|---|
| 1 | `excess_kurtosis` | Fourth standardized moment minus three |
| 2 | `signed1` | Signed autocorrelation at one minute |
| 3–5 | `abs1`, `abs10`, `abs50` | Absolute growth rate autocorrelation at one, ten and 50 minutes |
| 6–7 | `signed_rmse`, `abs_rmse` | Root mean square errors of the signed and absolute autocorrelation curves at lags 1–50 |

SPY is an exchange-traded fund tracking the S&P 500. For the first five checks, the statistic must lie between the 10th and 90th percentiles of 136 overlapping six-session SPY windows. The last two measure distance from the pointwise median SPY curves. The files `spy-bounds.csv`, `spy-curves.csv` and `spy-curve-limits.csv` give the unrounded targets. The viewer extends both curves to 100 minutes. The normal fit and pointwise 95% bands around zero are visual references.

The screen leaves price level, volatility magnitude and volume unconstrained. Fluctuations in the simulated prices are much larger than in SPY.

## What do the policy measurements mean?

Each investor keeps the policy drawn at entry until exit. There are five intention states from selling to buying. The 15 instructions cover the three interior states and five neighbor signals from −2 to +2. An instruction is a step toward selling (−1), no change (0) or a step toward buying (+1). The initial draw weights each policy by exp(−E), where E = −JA, J is `social` and alignment A sums the step times half the signal over all 15 instructions. This Boltzmann distribution describes the initial policy draw. It makes no assumption of price equilibrium. In this open market, news at entry can affect replacement policies.

The columns `theory_H`, `theory_A` and `theory_E` describe the draw distribution. For the initial investors, `sample_H` is empirical Shannon entropy in nats, `unique_count` counts distinct policies and `mean_A` and `mean_E` average alignment and energy. The listener averages `listener_A` and `listener_E` cover only the `limit` seats that consult neighbors. All other seats use the zero signal. Everyone can trade.

## Files for analysis

- `markets.csv` and the four size-specific indexes link each selected seed to its compressed minute file via `path`. The viewer’s `number` runs from 1 to 100 within each size. The file `medians.csv` summarizes the five individual growth rate statistics by size.
- `settings.csv` reports the source counts for each group. In `reviewed.csv`, each reviewed seed is paired with the digest of its sequence of closes.
- `attempts.csv` records every start across the three sources. The field `accepted` records the seven checks and `selected` records inclusion in the 400. The file `supplement.csv` covers the targeted runs alone.
- `screening.csv` counts attempts, passes, selections and misses for each check by source, size and network. One start can miss multiple checks. The file `baseline-rates.csv` reports baseline qualification rates by population.
