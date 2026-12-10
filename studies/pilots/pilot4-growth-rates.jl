# ------------------------------------------------------------------------------------------------ #
# pilot4-growth-rates.jl
#
# Runs pilot 4, the growth rates of the price beside the one-minute growth rates of SPY, an
# exchange-traded fund that tracks the S&P 500 index.
#
# The market has one seat for each trader of a social graph. A seat keeps its place in the graph,
# and the player in a seat trades from it. A social player reads the intentions (Buy 1, Hold 0,
# Sell -1) that the traders its seat follows showed in the step before, and the bin of a social
# player is the sum of those intentions, rescaled to the range -4 to 4 and rounded. A price-sensitive
# player reads only the dealer's price, and each player is price-sensitive with the chance q and
# social otherwise. The policy of a player is the rule that gives a social player a signal, Buy,
# Hold, or Sell, for each bin it reads, and each player draws its policy from the entry mix, a
# distribution of policies. The conformity J of the entry mix favors the signal that has the sign of
# the bin, so that a social player moves with the traders it follows, and the Hold preference μ of
# the entry mix favors Hold signals. Each social player has a hidden color, a place on a ladder from
# the Sell end to the Buy end that sets its intention, and the news chance ν is the chance that news
# moves the hidden color of a social player one place up or down in a step. The dealer depth is the
# number of shares per trader that the dealer holds at the start, so that a deeper dealer moves its
# price less for each share that it buys or sells. The exit rule of the market says when a player
# leaves, and a new player takes the seat of each player who leaves. Under the exit rule "empty" of
# the baseline market, a player leaves when it owns no share or when its cash is below the dealer's
# price. Under the exit rule "turnover", the player in each seat leaves with the chance 0.001 in each
# step, and under the exit rule "closed", no player leaves.
#
# The growth rate of a step is the change in the logarithm of the price over the step, and the
# volatility is the standard deviation of the growth rates. The excess kurtosis is the fourth central
# moment of the growth rates divided by the squared variance, minus 3: a normal distribution has the
# excess kurtosis 0, and fat tails, more large growth rates than a normal distribution has, give a
# value above 0. The autocorrelation at lag k is the correlation between the growth rates of two
# steps that lie k steps apart. A block length of k steps sums each k consecutive growth rates into
# one growth rate over k steps, so that a block length of 10 turns one-minute growth rates into
# ten-minute growth rates. The pilot asks whether the baseline market produces growth rates with fat
# tails, no autocorrelation of the growth rates, and a slowly falling autocorrelation of the absolute
# growth rates, as the one-minute growth rates of SPY do, and sets one step of the market beside one
# minute of SPY. The function `isrealistic(...)` of `studies/src/Measures.jl` calls a run realistic
# when five statistics at a block length of 1 step pass their limits: the excess kurtosis lies above
# 1, the largest absolute autocorrelation of the growth rates at lags 2 to 20 lies below 0.05, the
# autocorrelation of the absolute growth rates lies above 0.05 at lag 10 and above 0 at lag 50, and
# fewer than 10% of the steps leave the price unchanged. The baseline market is qualitatively
# realistic when both replicates on all four graphs are realistic. If the baseline market is not
# realistic, the pilot names the scan cases that are realistic, each of which changes one setting of
# the baseline.
#
# Each case runs one phase of 30,000 steps and takes a snapshot of every player at the last step.
# The statistics use the last two thirds of the run, steps 10,001 to 30,000, so that the first 10,000
# steps, in which the market moves away from its start, stay out of the statistics. The summary also
# holds the volatility over the middle third of the run, steps 10,001 to 20,000, and over the last
# third, steps 20,001 to 30,000: a difference of more than a quarter between the two shows a market
# that is still changing. The 22 cases come in two groups. The group "baseline" runs the baseline
# market on each of the four graphs, the grid, the random graph, the preferential-attachment graph,
# and the small-world graph, with replicates 1 and 2: 8 cases. The group "scan" runs the
# preferential-attachment graph with replicate 1 and one setting away from the baseline: the Hold
# preference μ = -1, 1, or 2; the conformity J = 1, 2, or 4; the dealer depth 1 or 20; the news
# chance ν = 0.001 or 0.05; the exit rule "turnover" or "closed"; or the chance q = 0 or 5/225 that a
# player is price-sensitive: 14 cases. Every other setting comes from `baselinesettings()`, with
# μ = 0, J = 0, the dealer depth 5, ν = 0.01, q = 20/225, and the exit rule "empty". Every
# price-sensitive player reads the same price, the dealer's price, and the cases with q = 0 and
# q = 5/225 show the growth rates of a market with no price-sensitive players and of a market in
# which the chance q is a quarter of its baseline value. The runner `runcases(...)` reads the bins of
# the social players every 100 steps.
#
# The script runs the 22 cases into `studies/pilots/output/pilot4/`, writes the summary table
# `pilot4-summary.csv` and the verdict table `pilot4-verdict.csv` into `studies/pilots/results/`,
# draws the plots into `studies/pilots/output/pilot4/figs/`, and prints the verdict table. The SPY
# rows of the two tables come from the committed SPY statistics in
# `studies/pilots/results/spy-facts.csv`. The plots compare the market with the one-minute growth
# rates of SPY, which the plots read from the file named by the environment variable
# `SPY_ONE_MINUTE_FILE` and store nowhere. When the variable does not name an existing file, the
# plots show the market alone. A second start of the same command continues an interrupted run. Run
# the script from the repository root, on at most 10 threads:
#
#   SPY_ONE_MINUTE_FILE=/path/to/SPY-OHLCV-1-min-2025-2026.jld2 julia -t 10 --project=studies --startup-file=no studies/pilots/pilot4-growth-rates.jl
#
# The argument `smoke` runs the first 4 cases at 16 x 16 traders, with a phase of 300 steps, into a
# temporary folder, and writes no result table:
#
#   julia -t 4 --project=studies --startup-file=no studies/pilots/pilot4-growth-rates.jl smoke
#
# Functions (the shared helpers `windowrates`, `windowmean`, `checkthreads`, `issmoke`,
# `checksavedcase`, `numberlabel`, `graphwords`, and `factorindex` are in `studies/src/Pilots.jl`,
# and the measures `stylizedfacts`, `factsrow`, `isrealistic`, `acftable`, `poolmean`,
# `volatility`, and `spydays` are in `studies/src/Measures.jl`):
#
#   pilot4cases(; side, shrink)                   the 22 cases of the pilot
#   pilot4case(factors, side, steps)              one case, built from its factors
#   pilot4windows(T)                              the windows of a run of T steps
#   pilot4rows(case, loaded)                      the two summary rows of one saved case
#   pilot4spyrows(path)                           the SPY rows of the summary, from a file of SPY statistics
#   pilot4summary(folder, cases; spyfacts)        the summary table, two rows per case, then the SPY rows
#   pilot4verdictrow(summary, k)                  the verdict row of one row of the summary table
#   pilot4verdict(summary)                        the verdict table, the SPY row first, then one row per case
#   pilot4baseline(folder, summary)               the growth rates of the baseline market on each graph
#   pilot4spydays()                               the SPY growth rates, or none when the SPY file is not set
#   pilot4spytrace(spy, wanted)                   the first SPY growth rates, the trading days joined in order
#   pilot4standardized(days)                      the growth rates of all days, standardized
#   pilot4density(values, width)                  the density of the values in bins of one width
#   pilot4ratesplot(graphs, spy, path)            the plot of the growth rates over time
#   pilot4distributionplot(graphs, spy, path)     the plot of the distribution of the standardized growth rates
#   pilot4acfplot(graphs, spy, path)              the plot of the autocorrelations against the lag
#   pilot4plots(folder, summary)                  writes every plot and returns the paths of the files
#   main()                                        runs the pilot and prints the verdict table
# ------------------------------------------------------------------------------------------------ #

# load the study code, unless the test runner has already loaded it -
if (isdefined(Main, :baselinesettings) == false)
    include(joinpath(@__DIR__, "..", "Include.jl"))
end

# write the plots to files, with no window, on a computer with or without a display -
ENV["GKSwstype"] = "100"
using Plots

"""
    pilot4cases(; side::Int64 = 256, shrink::Int64 = 1) -> Vector

Return the 22 cases of pilot 4. Each case runs one phase of `div(30000, shrink)` steps on a market of `side^2` traders
and takes a snapshot of every player at the last step. The cases come in two groups, in this order:

- The group `"baseline"`: the baseline market of `baselinesettings()` on the grid, the random graph, the
  preferential-attachment graph, and the small-world graph, in that order, with the replicates r = 1 and 2, the
  replicate innermost: 8 cases.
- The group `"scan"`: the baseline market on the preferential-attachment graph with the replicate r = 1 and one
  setting changed, in this order: the Hold preference μ = -1, 1, and 2; the conformity J = 1, 2, and 4; the dealer
  depth 1 and 20; the news chance ν = 0.001 and 0.05; the exit rule `"turnover"` and `"closed"`; and the chance
  q = 0 and 5/225 that a player is price-sensitive: 14 cases.

The entry mix is the distribution from which every player draws its policy, the rule that gives a social player a
signal, Buy, Hold, or Sell, for each bin it reads. The bin of a social player is the sum of the intentions (Buy 1,
Hold 0, Sell -1) that the traders its seat follows showed in the step before, rescaled to the range -4 to 4 and
rounded. The Hold preference μ of the entry mix favors Hold signals, and the conformity J of the entry mix favors the
signal that has the sign of the bin. The dealer depth is the number of shares per trader that the dealer holds at the
start, and the news chance ν is the chance that news moves the hidden color of a social player, the place on a ladder
from the Sell end to the Buy end that sets its intention, one place up or down in a step. A price-sensitive player
reads only the dealer's price, and each player is price-sensitive with the chance q and social otherwise. Every
price-sensitive player reads the same price, and the cases with q = 0 and q = 5/225 show the growth rates of a market
with no price-sensitive players and of a market in which the chance q is a quarter of its baseline value. The exit
rule says when a player leaves. The baseline settings have μ = 0, J = 0, the dealer depth 5, ν = 0.01, q = 20/225,
and the exit rule `"empty"`, under which a player leaves when it owns no share or when its cash is below the dealer's
price. Under the exit rule `"turnover"`, the player in each seat leaves with the chance 0.001 in each step, and under
the exit rule `"closed"`, no player leaves.

### Arguments
- `side::Int64`: the number of traders along one side of the square of traders; the default is `256`.
- `shrink::Int64`: the number that divides the number of steps of the phase; the default is `1`.

### Returns
- `Vector`: the 22 cases, each a NamedTuple that `pilot4case(...)` builds.

### Example
```julia
cases = pilot4cases(; side = 16, shrink = 100);
cases[1].name     # "baseline-grid-r1"
cases[9].name     # "scan-mu-1-preferential-r1"
cases[1].phases   # [(steps = 300,)]
```

### Throws
- `ArgumentError`: when `shrink` is less than 1 or greater than 30000, because the phase needs at least one step.
"""
function pilot4cases(; side::Int64 = 256, shrink::Int64 = 1)::Vector

    # check that the phase keeps at least one step -
    if (shrink < 1 || shrink > 30000)
        throw(ArgumentError("shrink must lie between 1 and 30000, but it is $(shrink)"))
    end
    steps = div(30000, shrink)

    # the factors of the baseline market: the exit rule, the Hold preference μ, the conformity J, the dealer depth,
    # the news chance ν, and the chance q of the baseline settings -
    base = baselinesettings()
    cases = NamedTuple[]

    # the group baseline: the baseline market on each graph, with the replicate innermost -
    for kind in ["grid", "random", "preferential", "smallworld"]
        for r in [1, 2]
            factors = (group = "baseline", exit = base.exit, mu = base.hold, J = base.conformity, depth = base.depth,
                nu = base.news, q = base.pricesensitive, kind = kind, r = r)
            push!(cases, pilot4case(factors, side, steps))
        end
    end

    # the group scan: the preferential-attachment graph with replicate 1, and one setting away from the baseline -
    scanbase = (group = "scan", exit = base.exit, mu = base.hold, J = base.conformity, depth = base.depth,
        nu = base.news, q = base.pricesensitive, kind = "preferential", r = 1)
    changes = [(mu = -1.0,), (mu = 1.0,), (mu = 2.0,), (J = 1.0,), (J = 2.0,), (J = 4.0,), (depth = 1.0,),
        (depth = 20.0,), (nu = 0.001,), (nu = 0.05,), (exit = "turnover",), (exit = "closed",), (q = 0.0,),
        (q = 5 / 225,)]
    for change in changes
        push!(cases, pilot4case(merge(scanbase, change), side, steps))
    end

    return cases
end

"""
    pilot4case(factors::NamedTuple, side::Int64, steps::Int64) -> NamedTuple

Return one case of pilot 4, built from its factors, the settings that vary between the cases of the pilot. The
settings of the case are the baseline settings with the side `side`, the graph `factors.kind`, the exit rule
`factors.exit`, the Hold preference μ (the setting `hold`) set to `factors.mu`, the conformity J (the setting
`conformity`) set to `factors.J`, the dealer depth (the setting `depth`) set to `factors.depth`, the news chance ν (the
setting `news`) set to `factors.nu`, the chance q that a player is price-sensitive (the setting `pricesensitive`) set
to `factors.q`, and the graph seed and the market seed set to the replicate `factors.r`. Every other setting comes
from `baselinesettings()`. The case runs one phase of `steps` steps and takes a snapshot of every player at its last
step. The name of the case joins with `-` the group, then each factor that differs from the baseline settings, and
then the graph and the replicate after `r`. A changed exit rule appears as its name, and a changed Hold preference μ,
conformity J, dealer depth, or news chance ν appears as `mu`, `J`, `depth`, or `nu` followed by its value as
`numberlabel(...)` writes it. A changed chance q appears as `q` followed by the number of price-sensitive players per
225 players, `round(Int64, 225 q)`, as in pilot 2, so that the chance q = 5/225 appears as `q5`.

### Arguments
- `factors::NamedTuple`: the factors of the case, with the fields `group`, `exit`, `mu`, `J`, `depth`, `nu`, `q`,
  `kind`, and `r`.
- `side::Int64`: the number of traders along one side of the square of traders.
- `steps::Int64`: the number of steps of the phase.

### Returns
- `NamedTuple`: the case, with the fields `name`, `settings`, `phases`, `snapshots`, and `factors`. The runner reads
  the first four fields, and the summary reads the field `factors`.

### Example
```julia
factors = (group = "scan", exit = "empty", mu = 0.0, J = 0.0, depth = 5.0, nu = 0.01, q = 5 / 225,
    kind = "preferential", r = 1);
case = pilot4case(factors, 16, 300);
case.name     # "scan-q5-preferential-r1"
case.phases   # [(steps = 300,)]
```

### Throws
- `InexactError`: when a factor that differs from the baseline settings is a whole number outside the range of
  `Int64`, as `numberlabel(...)` throws, or when the chance q differs from the baseline settings and 225 q is not
  finite or lies outside the range of `Int64`, as `round(...)` throws.
"""
function pilot4case(factors::NamedTuple, side::Int64, steps::Int64)::NamedTuple

    # the settings: the baseline, the side, the graph, the exit rule, μ, J, the dealer depth, ν, q, and the seeds -
    settings = merge(baselinesettings(), (side = side, kind = factors.kind, exit = factors.exit, hold = factors.mu,
        conformity = factors.J, depth = factors.depth, news = factors.nu, pricesensitive = factors.q))
    settings = withreplicate(settings, factors.r)

    # one phase, which keeps every setting of the case, and a snapshot at its last step -
    phases = [(steps = steps,)]
    snapshots = phaseends(phases)

    # the name joins the group, each factor that differs from the baseline settings, the graph, and the replicate -
    base = baselinesettings()
    parts = [factors.group]
    if (factors.exit != base.exit)
        push!(parts, factors.exit)
    end
    if (factors.mu != base.hold)
        push!(parts, "mu" * numberlabel(factors.mu))
    end
    if (factors.J != base.conformity)
        push!(parts, "J" * numberlabel(factors.J))
    end
    if (factors.depth != base.depth)
        push!(parts, "depth" * numberlabel(factors.depth))
    end
    if (factors.nu != base.news)
        push!(parts, "nu" * numberlabel(factors.nu))
    end

    # a changed chance q appears as the number of price-sensitive players per 225 players, as in pilot 2 -
    if (factors.q != base.pricesensitive)
        push!(parts, "q" * string(round(Int64, 225 * factors.q)))
    end
    append!(parts, [factors.kind, "r" * string(factors.r)])
    name = join(parts, "-")

    return (name = name, settings = settings, phases = phases, snapshots = snapshots, factors = factors)
end

"""
    pilot4windows(T::Int64) -> NamedTuple

Return the windows of a run of `T` steps that pilot 4 reads. The growth rate of a step is the change in the logarithm
of the price over the step. The statistics of the growth rates use the last two thirds of the run, so that the first
third, in which the market moves away from its start, stays out of the statistics.

### Arguments
- `T::Int64`: the last step of the run, from `phaseends(...)`.

### Returns
- `NamedTuple`: the fields `stats`, the steps of the statistics, `div(T, 3) + 1` to `T`; `first`, the steps of the
  middle third of the run, `div(T, 3) + 1` to `div(2T, 3)`; `last`, the steps of the last third of the run,
  `div(2T, 3) + 1` to `T`; and `trace`, the steps of the plot of the growth rates over time, the first
  `max(1, div(T, 15))` steps of the last third. For a run of 30,000 steps, the four windows are the steps 10,001 to
  30,000, 10,001 to 20,000, 20,001 to 30,000, and 20,001 to 22,000.

### Example
```julia
windows = pilot4windows(300);
windows.stats   # 101:300
windows.trace   # 201:220
```
"""
function pilot4windows(T::Int64)::NamedTuple

    # the ends of the first and the second third of the run -
    third = div(T, 3)
    twothirds = div(2 * T, 3)

    # the trace of the plot over time holds a fifteenth of the run, and at least one step -
    tracelength = max(1, div(T, 15))

    return (stats = (third + 1):T, first = (third + 1):twothirds, last = (twothirds + 1):T,
        trace = (twothirds + 1):(twothirds + tracelength))
end

"""
    pilot4rows(case::NamedTuple, loaded::NamedTuple) -> Vector{NamedTuple}

Return the two summary rows of one saved case, the row for a block length of 1 step and the row for a block length
of 10 steps. A block length of k steps sums each k consecutive growth rates into one growth rate over k steps. The
docstring of `pilot4summary(...)` describes each column of the rows. The function reads the value of step `k` from
row `k` of the record, and before each call of `pilot4rows(...)`, the function `pilot4summary(...)` checks with
`checksavedcase(...)` that the record holds one row per step.

### Arguments
- `case::NamedTuple`: the case, with the fields `name` and `factors`, as `pilot4case(...)` builds it.
- `loaded::NamedTuple`: the saved run of the case, as `loadcase(...)` returns it.

### Returns
- `Vector{NamedTuple}`: the two summary rows, first the row of the block length 1, then the row of the block length
  10, each with the columns of the summary table of `pilot4summary(...)`.

### Example
```julia
folder = mktempdir();
case = pilot4cases(; side = 16, shrink = 100)[1];
runcases([case], folder; binevery = 100);
rows = pilot4rows(case, loadcase(joinpath(folder, case.name)));
```

### Throws
- `BoundsError`: when the record holds fewer rows than the last step of the run, as `windowrates(...)` throws.
"""
function pilot4rows(case::NamedTuple, loaded::NamedTuple)::Vector{NamedTuple}

    # the record, the prices, and the windows of the run, placed from the last step of the run -
    record = loaded.record
    price = record.price
    windows = pilot4windows(phaseends(loaded.phases)[end])

    # the growth rates of the steps of the statistics; the growth rates of a run form one day -
    rates = windowrates(price, windows.stats)

    # the mean of the Buy share plus the Sell share over the steps of the statistics -
    activity = windowmean(record.buyshare .+ record.sellshare, windows.stats)

    # the volatility over the middle third and over the last third of the run -
    volatilityfirst = volatility([windowrates(price, windows.first)])
    volatilitylast = volatility([windowrates(price, windows.last)])

    # the name and the factors of the case, and the measures of the run, which both rows repeat -
    f = case.factors
    factors = (name = case.name, group = f.group, exit = f.exit, mu = f.mu, J = f.J, depth = f.depth, nu = f.nu,
        q = f.q, kind = f.kind, r = f.r)
    measures = (activity = activity, volatilityfirst = volatilityfirst, volatilitylast = volatilitylast)

    # one row for the block length 1 and one row for the block length 10 -
    rows = NamedTuple[]
    for block in [1, 10]
        facts = factsrow(case.name, block, stylizedfacts([rates]; block = block))
        push!(rows, merge(factors, facts, measures))
    end

    return rows
end

"""
    pilot4spyrows(path::String) -> Vector{NamedTuple}

Return the SPY rows of the summary table of pilot 4, read from a file of SPY statistics, for example
`studies/pilots/results/spy-facts.csv`, which `studies/pilots/spy-statistics.jl` writes. SPY is an exchange-traded fund
that tracks the S&P 500 index. The file holds one row per block length, with the columns of `factsrow(...)`: the
statistics of the one-minute growth rates of SPY, and no growth rate itself. A block length of k minutes sums each k
consecutive one-minute growth rates of a trading day into one growth rate over k minutes. Each SPY row carries the
name and the label `"SPY"`, the statistics of its row of the file, and `missing` in every factor and in every measure
of a run.

### Arguments
- `path::String`: the path of the file of SPY statistics.

### Returns
- `Vector{NamedTuple}`: the SPY rows, one per row of the file, in the order of the file, each with the columns of the
  summary table of `pilot4summary(...)`; an empty vector when no file exists at `path`.

### Example
```julia
rows = pilot4spyrows(joinpath("studies", "pilots", "results", "spy-facts.csv"));
rows[1].kurtosis   # the excess kurtosis of the one-minute growth rates of SPY
```

### Throws
- `ArgumentError`: when the file lacks one of the columns of `factsrow(...)`.
"""
function pilot4spyrows(path::String)::Vector{NamedTuple}

    # a missing file gives no SPY row -
    rows = NamedTuple[]
    if (isfile(path) == false)
        return rows
    end

    # the statistics of the file, one row per block length -
    facts = CSV.read(path, DataFrame)

    # one SPY row per row of the file, with no factor and no measure of a run -
    for k in 1:nrow(facts)
        push!(rows, (name = "SPY", group = missing, exit = missing, mu = missing, J = missing, depth = missing,
            nu = missing, q = missing, kind = missing, r = missing, label = "SPY", block = Int64(facts.block[k]),
            n = Int64(facts.n[k]), volatility = Float64(facts.volatility[k]), kurtosis = Float64(facts.kurtosis[k]),
            tail3 = Float64(facts.tail3[k]), tail5 = Float64(facts.tail5[k]), hill = Float64(facts.hill[k]),
            zeros = Float64(facts.zeros[k]), acf1 = Float64(facts.acf1[k]), acfmax = Float64(facts.acfmax[k]),
            absacf1 = Float64(facts.absacf1[k]), absacf10 = Float64(facts.absacf10[k]),
            absacf50 = Float64(facts.absacf50[k]), absacf100 = Float64(facts.absacf100[k]),
            realistic = Bool(facts.realistic[k]), activity = missing, volatilityfirst = missing,
            volatilitylast = missing))
    end

    return rows
end

"""
    pilot4summary(folder::String, cases::Vector;
        spyfacts::String = joinpath(@__DIR__, "results", "spy-facts.csv")) -> DataFrame

Return the summary table of pilot 4: two rows per case, read from the runs that `runcases(...)` saved into the folder
`folder`, and then the SPY rows of the file of SPY statistics `spyfacts`. SPY is an exchange-traded fund that tracks
the S&P 500 index. Before the function reads a case, the function `checksavedcase(...)` checks that the saved settings
and the saved phases equal the settings and the phases of the case. T is the last step of the run, from
`phaseends(...)`, and `pilot4windows(T)` places the windows. The growth rate of step `k` is the change in the logarithm
of the price over step `k`, and the growth rates of the steps of the statistics, `div(T, 3) + 1` to T, are
`rates = windowrates(price, (div(T, 3) + 1):T)`. The growth rates of a run form one day, `[rates]`, as each trading
day of SPY forms one day of one-minute growth rates. A block length of k steps sums each k consecutive growth rates
into one growth rate over k steps. The Buy share and the Sell share of a step are the shares of social players who
intend to buy and who intend to sell; a social player reads the traders its seat follows, and a price-sensitive player
reads only the dealer's price. The columns of the summary table are:

- `name`: the name of the case, which is also the name of its folder; `"SPY"` in a SPY row.
- `group`, `exit`, `mu`, `J`, `depth`, `nu`, `q`, `kind`, `r`: the factors of the case, from the field `factors` of
  the case: the group, `"baseline"` or `"scan"`; the exit rule; the Hold preference μ; the conformity J; the dealer
  depth; the news chance ν; the chance q that a player is price-sensitive; the graph; and the replicate. Each factor
  is `missing` in a SPY row.
- `label`, `block`, `n`, `volatility`, `kurtosis`, `tail3`, `tail5`, `hill`, `zeros`, `acf1`, `acfmax`, `absacf1`,
  `absacf10`, `absacf50`, `absacf100`, `realistic`: the columns of `factsrow(name, block, stylizedfacts([rates];
  block = block))`, with the block length `block` = 1 in the first row of a case and 10 in the second row. The column
  `label` repeats the name of the case, `volatility` is the volatility, the standard deviation of the growth rates,
  `kurtosis` is the excess kurtosis, the fourth central moment of the growth rates divided by the squared variance,
  minus 3, and `acf1` to `absacf100` are autocorrelations of the growth rates and of the absolute growth rates; the
  docstrings of `stylizedfacts(...)` and `isrealistic(...)` in `studies/src/Measures.jl` define every column. In a
  SPY row, the same columns come from the file `spyfacts`, with the label `"SPY"`.
- `activity`: the mean of the Buy share plus the Sell share over the steps of the statistics; `missing` in a SPY row.
- `volatilityfirst`: the volatility over the middle third of the run, steps `div(T, 3) + 1` to `div(2T, 3)`;
  `missing` in a SPY row.
- `volatilitylast`: the volatility over the last third of the run, steps `div(2T, 3) + 1` to T; `missing` in a SPY
  row.

### Arguments
- `folder::String`: the folder that holds one folder per case.
- `cases::Vector`: the cases, each with the fields `name`, `settings`, `phases`, and `factors`, as `pilot4cases(...)`
  returns them.
- `spyfacts::String`: the path of the file of SPY statistics; the default is the committed file
  `studies/pilots/results/spy-facts.csv`. A missing file leaves the SPY rows out of the summary table.

### Returns
- `DataFrame`: the summary table, two rows per case in the order of `cases`, then one SPY row per row of the file
  `spyfacts`.

### Example
```julia
folder = mktempdir();
cases = pilot4cases(; side = 16, shrink = 100)[1:4];
runcases(cases, folder; binevery = 100);
table = pilot4summary(folder, cases);
```

### Throws
- `ArgumentError`: when the folder of a case holds no file `done`, as `loadcase(...)` throws; when the saved settings,
  the saved phases, or the record of a case do not match the case, as `checksavedcase(...)` throws; or when the file
  `spyfacts` lacks a column of `factsrow(...)`, as `pilot4spyrows(...)` throws.
"""
function pilot4summary(folder::String, cases::Vector;
    spyfacts::String = joinpath(@__DIR__, "results", "spy-facts.csv"))::DataFrame

    # the summary table, with a column type for each column; the factors and the measures of a run are missing in
    # the SPY rows -
    table = DataFrame(name = String[], group = Union{Missing, String}[], exit = Union{Missing, String}[],
        mu = Union{Missing, Float64}[], J = Union{Missing, Float64}[], depth = Union{Missing, Float64}[],
        nu = Union{Missing, Float64}[], q = Union{Missing, Float64}[], kind = Union{Missing, String}[],
        r = Union{Missing, Int64}[], label = String[], block = Int64[], n = Int64[], volatility = Float64[],
        kurtosis = Float64[], tail3 = Float64[], tail5 = Float64[], hill = Float64[], zeros = Float64[],
        acf1 = Float64[], acfmax = Float64[], absacf1 = Float64[], absacf10 = Float64[], absacf50 = Float64[],
        absacf100 = Float64[], realistic = Bool[], activity = Union{Missing, Float64}[],
        volatilityfirst = Union{Missing, Float64}[], volatilitylast = Union{Missing, Float64}[])

    # read each case, check that its saved run matches it, and add its two rows -
    for case in cases
        loaded = loadcase(joinpath(folder, case.name))
        checksavedcase(loaded, case)
        for row in pilot4rows(case, loaded)
            push!(table, row)
        end
    end

    # add the SPY rows of the file of SPY statistics, when the file exists -
    for row in pilot4spyrows(spyfacts)
        push!(table, row)
    end

    return table
end

"""
    pilot4verdictrow(summary::DataFrame, k::Int64) -> NamedTuple

Return the verdict row of row `k` of the summary table of pilot 4. The docstring of `pilot4verdict(...)` describes each
column of the row.

### Arguments
- `summary::DataFrame`: a table with the columns `name`, `group`, `exit`, `mu`, `J`, `depth`, `nu`, `q`, `kind`, `r`,
  `kurtosis`, `acfmax`, `absacf10`, `absacf50`, `zeros`, `realistic`, `volatilityfirst`, and `volatilitylast`, for
  example the summary table of `pilot4summary(...)`.
- `k::Int64`: the number of the row of the summary table.

### Returns
- `NamedTuple`: the verdict row, with the columns of the verdict table of `pilot4verdict(...)`.

### Example
```julia
row = pilot4verdictrow(pilot4summary(folder, cases), 1);
```

### Throws
- `ArgumentError`: when the summary table lacks one of the 18 columns that the function reads.
- `BoundsError`: when the summary table has fewer than `k` rows.
"""
function pilot4verdictrow(summary::DataFrame, k::Int64)::NamedTuple

    # the volatility over the middle third and over the last third of the run, missing in a SPY row -
    volatilityfirst = summary.volatilityfirst[k]
    volatilitylast = summary.volatilitylast[k]

    # changing: the volatility over the last third differs from the volatility over the middle third by more than a
    # quarter of the volatility over the middle third -
    changing = missing
    if (ismissing(volatilityfirst) == false && ismissing(volatilitylast) == false)
        changing = abs(volatilitylast - volatilityfirst) > 0.25 * volatilityfirst
    end

    # collect the row: the name, the factors, the five numbers that isrealistic(...) reads, realistic, and the
    # volatility over the two thirds -
    return (name = String(summary.name[k]), group = summary.group[k], exit = summary.exit[k], mu = summary.mu[k],
        J = summary.J[k], depth = summary.depth[k], nu = summary.nu[k], q = summary.q[k], kind = summary.kind[k],
        r = summary.r[k], kurtosis = Float64(summary.kurtosis[k]), acfmax = Float64(summary.acfmax[k]),
        absacf10 = Float64(summary.absacf10[k]), absacf50 = Float64(summary.absacf50[k]),
        zeros = Float64(summary.zeros[k]), realistic = Bool(summary.realistic[k]), volatilityfirst = volatilityfirst,
        volatilitylast = volatilitylast, changing = changing)
end

"""
    pilot4verdict(summary::DataFrame) -> DataFrame

Return the verdict table of pilot 4: first the SPY row of the summary table at the block length 1, then one row per
case at the block length 1, in the order of the summary table. SPY is an exchange-traded fund that tracks the S&P 500
index, and a SPY row is a row of the summary table with the label `"SPY"`. A block length of k steps sums each k
consecutive growth rates into one growth rate over k steps; the verdict reads the block length 1 only, the one-minute
growth rates of SPY and the growth rates of single steps of the market. A summary table with no SPY row gives a verdict
table with no SPY row. The growth rate of a step is the change in the logarithm of the price over the step, and the
volatility is the standard deviation of the growth rates. The columns of the verdict table are:

- `name`: the name of the case, or `"SPY"`.
- `group`, `exit`, `mu`, `J`, `depth`, `nu`, `q`, `kind`, `r`: the factors of the case, the group, the exit rule, the
  Hold preference μ, the conformity J, the dealer depth, the news chance ν, the chance q that a player is
  price-sensitive, the graph, and the replicate; `missing` in the SPY row.
- `kurtosis`, `acfmax`, `absacf10`, `absacf50`, `zeros`: the five numbers that `isrealistic(...)` reads, from the
  summary table: the excess kurtosis of the growth rates, the largest absolute autocorrelation of the growth rates at
  lags 2 to 20, the autocorrelations of the absolute growth rates at lags 10 and 50, and the share of growth rates
  equal to 0, the steps in which the price did not change.
- `realistic`: the value of `isrealistic(...)` from the summary table: `true` when the excess kurtosis lies above 1,
  `acfmax` below 0.05, `absacf10` above 0.05, `absacf50` above 0, and `zeros` below 0.10.
- `volatilityfirst`, `volatilitylast`: the volatility over the middle third and over the last third of the run, from
  the summary table; `missing` in the SPY row.
- `changing`: the value `true` when `abs(volatilitylast - volatilityfirst) > 0.25 * volatilityfirst`, that is, when the
  volatility over the last third differs from the volatility over the middle third by more than a quarter, which shows
  a market that is still changing; `missing` in the SPY row.

### Arguments
- `summary::DataFrame`: a table with the columns `name`, `group`, `exit`, `mu`, `J`, `depth`, `nu`, `q`, `kind`, `r`,
  `label`, `block`, `kurtosis`, `acfmax`, `absacf10`, `absacf50`, `zeros`, `realistic`, `volatilityfirst`, and
  `volatilitylast`, for example the summary table of `pilot4summary(...)`.

### Returns
- `DataFrame`: the verdict table, with the columns `name`, `group`, `exit`, `mu`, `J`, `depth`, `nu`, `q`, `kind`,
  `r`, `kurtosis`, `acfmax`, `absacf10`, `absacf50`, `zeros`, `realistic`, `volatilityfirst`, `volatilitylast`, and
  `changing`.

### Example
```julia
verdict = pilot4verdict(pilot4summary(folder, cases));
verdict.name[1]   # "SPY"
```

### Throws
- `ArgumentError`: when two rows of the summary table have the same name and block length, or when the summary table
  lacks one of the 20 columns that the verdict reads.
"""
function pilot4verdict(summary::DataFrame)::DataFrame

    # reject two rows with the same name and block length, as factorindex(...) does -
    factorindex(summary, [:name, :block])

    # the verdict table; the factors, the volatility over the two thirds, and changing are missing in the SPY row -
    verdict = DataFrame(name = String[], group = Union{Missing, String}[], exit = Union{Missing, String}[],
        mu = Union{Missing, Float64}[], J = Union{Missing, Float64}[], depth = Union{Missing, Float64}[],
        nu = Union{Missing, Float64}[], q = Union{Missing, Float64}[], kind = Union{Missing, String}[],
        r = Union{Missing, Int64}[], kurtosis = Float64[], acfmax = Float64[], absacf10 = Float64[],
        absacf50 = Float64[], zeros = Float64[], realistic = Bool[], volatilityfirst = Union{Missing, Float64}[],
        volatilitylast = Union{Missing, Float64}[], changing = Union{Missing, Bool}[])

    # the SPY row at the block length 1 first -
    for k in 1:nrow(summary)
        if (summary.label[k] == "SPY" && summary.block[k] == 1)
            push!(verdict, pilot4verdictrow(summary, k))
        end
    end

    # then one row per case at the block length 1, in the order of the summary -
    for k in 1:nrow(summary)
        if (summary.label[k] != "SPY" && summary.block[k] == 1)
            push!(verdict, pilot4verdictrow(summary, k))
        end
    end

    return verdict
end

"""
    pilot4baseline(folder::String, summary::DataFrame) -> Vector{NamedTuple}

Return the growth rates of the baseline market on each graph, read from the saved runs of the cases of the group
`"baseline"` in the summary table. The growth rate of a step is the change in the logarithm of the price over the step,
and `pilot4windows(...)` places the windows of each run from the last step of the run. The graphs come in the order
grid, random, preferential-attachment, small-world, and a graph with no baseline case in the summary table is left
out.

### Arguments
- `folder::String`: the folder that holds one folder per case.
- `summary::DataFrame`: the summary table of `pilot4summary(...)`.

### Returns
- `Vector{NamedTuple}`: one entry per graph, with the fields `kind`, the graph; `r`, the replicate of the first case
  of the graph in the summary table; `days`, the growth rates of the steps of the statistics of each case of the graph,
  one day per case, in the order of the summary table; `statsteps`, the steps of the statistics of the run of
  replicate `r`; `trace`, the growth rates of the run of replicate `r` that the plot of the growth rates over time
  shows; and `tracesteps`, the steps that the plot of the growth rates over time shows, the window `trace` of
  `pilot4windows(...)`.

### Example
```julia
graphs = pilot4baseline(folder, pilot4summary(folder, cases));
graphs[1].kind   # "grid"
```

### Throws
- `ArgumentError`: when the folder of a baseline case of the summary table holds no file `done`, as `loadcase(...)`
  throws.
- `BoundsError`: when the record of a baseline case holds fewer rows than the last step of its run, as
  `windowrates(...)` throws.
"""
function pilot4baseline(folder::String, summary::DataFrame)::Vector{NamedTuple}

    # one entry per graph with a baseline case -
    graphs = NamedTuple[]
    for kind in ["grid", "random", "preferential", "smallworld"]

        # the growth rates of each baseline case of the graph, and the trace of the first of them -
        days = Vector{Vector{Float64}}()
        r = 0
        statsteps = 1:0
        trace = Float64[]
        tracesteps = 1:0
        for k in 1:nrow(summary)

            # one row per case: the baseline case of the graph at the block length 1; a SPY row has no group -
            if (isequal(summary.group[k], "baseline") == true && isequal(summary.kind[k], kind) == true &&
                summary.block[k] == 1)
                loaded = loadcase(joinpath(folder, String(summary.name[k])))
                price = loaded.record.price
                windows = pilot4windows(phaseends(loaded.phases)[end])
                push!(days, windowrates(price, windows.stats))

                # the first case of the graph gives the trace of the plot over time -
                if (r == 0)
                    r = summary.r[k]
                    statsteps = windows.stats
                    trace = windowrates(price, windows.trace)
                    tracesteps = windows.trace
                end
            end
        end

        # keep a graph with at least one case -
        if (isempty(days) == false)
            push!(graphs, (kind = kind, r = r, days = days, statsteps = statsteps, trace = trace,
                tracesteps = tracesteps))
        end
    end

    return graphs
end

"""
    pilot4spydays() -> Vector{Vector{Float64}}

Return the one-minute growth rates of SPY, an exchange-traded fund that tracks the S&P 500 index, one day per trading
day, read with `spydays(...)` from the file named by the environment variable `SPY_ONE_MINUTE_FILE`. The growth rate of
a minute is the change in the logarithm of the price over the minute. The function stores none of the growth rates.
When the variable is not set, or names no existing file, the function logs the one line `the SPY comparison was
skipped ...` and returns no day, so that the plots show the market alone.

### Arguments
- None.

### Returns
- `Vector{Vector{Float64}}`: the growth rates of each trading day; an empty vector when the variable does not name an
  existing file.

### Example
```julia
spy = pilot4spydays();
length(spy)   # the number of trading days, or 0 when the SPY comparison is skipped
```

### Throws
- `KeyError`: when the file holds no object under the key `dataset`, as `spydays(...)` throws when it reads the file.
- `ArgumentError`: when the table under the key `dataset` lacks the column `timestamp` or the column `close`, as
  `spydays(...)` throws when it reads the table.
- `FieldError`: when the object under the key `dataset` is not a table, as `spydays(...)` throws when it reads the
  object.
- `JLD2.InvalidDataException` or `EOFError`: when the file is not a JLD2 file, as `spydays(...)` throws when it opens
  the file; which of the two errors JLD2 throws depends on the length of the file.
"""
function pilot4spydays()::Vector{Vector{Float64}}

    # the path of the SPY file, empty when the variable is not set -
    path = get(ENV, "SPY_ONE_MINUTE_FILE", "")

    # with no SPY file, say so in one line and return no day -
    if (path == "" || isfile(path) == false)
        @info "the SPY comparison was skipped, because the environment variable SPY_ONE_MINUTE_FILE does not name " *
            "an existing file; the plots show the market alone"
        return Vector{Vector{Float64}}()
    end

    return spydays(path)
end

"""
    pilot4spytrace(spy::Vector{Vector{Float64}}, wanted::Int64) -> NamedTuple

Return the first `wanted` one-minute growth rates of SPY, an exchange-traded fund that tracks the S&P 500 index, with
the trading days joined in order. A growth rate joins two minutes of the same trading day, so the joined growth rates
hold no move of the price over a night.

### Arguments
- `spy::Vector{Vector{Float64}}`: the growth rates of each trading day, as `pilot4spydays()` returns them.
- `wanted::Int64`: the number of growth rates.

### Returns
- `NamedTuple`: the fields `rates`, the first `wanted` growth rates, or every growth rate when the days hold fewer;
  and `starts`, the place in `rates` of the first growth rate of each trading day after the first.

### Example
```julia
trace = pilot4spytrace([[1.0, 2.0, 3.0], [4.0, 5.0], [6.0, 7.0, 8.0]], 6);
trace.rates    # [1.0, 2.0, 3.0, 4.0, 5.0, 6.0]
trace.starts   # [4, 6]
```
"""
function pilot4spytrace(spy::Vector{Vector{Float64}}, wanted::Int64)::NamedTuple

    # the joined growth rates, and the place of the start of each trading day after the first -
    rates = Float64[]
    starts = Int64[]
    for day in spy

        # stop when the trace is full -
        if (length(rates) >= wanted)
            break
        end

        # a trading day with growth rates, after the first such day, marks its start -
        if (isempty(day) == false && isempty(rates) == false)
            push!(starts, length(rates) + 1)
        end

        # add the growth rates of the day until the trace is full -
        for x in day
            if (length(rates) >= wanted)
                break
            end
            push!(rates, x)
        end
    end

    return (rates = rates, starts = starts)
end

"""
    pilot4standardized(days::Vector{Vector{Float64}}) -> Vector{Float64}

Return the standardized growth rates of all days pooled: each growth rate minus the mean of all growth rates of all
days, divided by the volatility of all growth rates of all days. The volatility is the standard deviation of the growth
rates, and `poolmean(...)` and `volatility(...)` pool the days. The growth rates of a market with a volatility of 0 or
of no growth rate have no standardized value.

### Arguments
- `days::Vector{Vector{Float64}}`: one vector of growth rates per day.

### Returns
- `Vector{Float64}`: the standardized growth rates, day after day; an empty vector when the volatility is not a finite
  number above 0.

### Example
```julia
pilot4standardized([[1.0, 3.0], [1.0, 3.0]])   # [-1.0, 1.0, -1.0, 1.0]
```
"""
function pilot4standardized(days::Vector{Vector{Float64}})::Vector{Float64}

    # the mean and the volatility of all growth rates of all days -
    center = poolmean(days)
    scale = volatility(days)

    # a volatility that is not a finite number above 0 gives no standardized value -
    standardized = Float64[]
    if (isfinite(scale) == false || scale <= 0.0)
        return standardized
    end

    # standardize each growth rate of each day -
    for day in days
        for x in day
            push!(standardized, (x - center) / scale)
        end
    end

    return standardized
end

"""
    pilot4density(values::Vector{Float64}, width::Float64) -> NamedTuple

Return the density of the values in bins of the width `width`: bin `b` holds the values nearest to `b * width`, and its
density is the number of values in the bin divided by the number of values times `width`. Bins with no value are left
out, so that a logarithmic axis can show every density.

### Arguments
- `values::Vector{Float64}`: the values, for example standardized growth rates; a value that is not finite is left
  out.
- `width::Float64`: the width of a bin, a number above 0.

### Returns
- `NamedTuple`: the fields `centers`, the center `b * width` of each bin with at least one value, from the smallest to
  the largest; and `densities`, the density of each of those bins. Both fields are empty when no value is finite.

### Example
```julia
density = pilot4density([0.0, 0.1, 0.6, -1.2], 0.5);
density.centers     # [-1.0, 0.0, 0.5]
density.densities   # [0.5, 1.0, 0.5]
```

### Throws
- `InexactError`: when a value divided by `width` lies outside the range of `Int64`.
"""
function pilot4density(values::Vector{Float64}, width::Float64)::NamedTuple

    # the finite values -
    finite = Float64[]
    for x in values
        if (isfinite(x) == true)
            push!(finite, x)
        end
    end

    # no finite value gives no bin -
    centers = Float64[]
    densities = Float64[]
    if (isempty(finite) == true)
        return (centers = centers, densities = densities)
    end

    # the largest distance of a bin from bin 0 -
    top = 0
    for x in finite
        top = max(top, abs(round(Int64, x / width)))
    end

    # count the values of each bin, bins -top to top -
    counts = zeros(Int64, 2 * top + 1)
    for x in finite
        b = round(Int64, x / width)
        counts[b + top + 1] += 1
    end

    # the center and the density of each bin with at least one value -
    total = length(finite)
    for k in eachindex(counts)
        if (counts[k] > 0)
            push!(centers, (k - top - 1) * width)
            push!(densities, counts[k] / (total * width))
        end
    end

    return (centers = centers, densities = densities)
end

"""
    pilot4ratesplot(graphs::Vector, spy::Vector{Vector{Float64}}, path::String) -> Bool

Write the plot of the growth rates over time. The growth rate of a step is the change in the logarithm of the price over
the step. The plot has one panel for the baseline market on each graph, one above the other, with the growth rates
`trace` of the entry of the graph in `graphs`, over the steps `tracesteps` of the run of replicate `r`: for a run of
30,000 steps, the first 2,000 steps of the last third of the run, steps 20,001 to 22,000. The panels of the market
share one vertical axis, so that the sizes of their growth rates compare directly. When `spy` holds the growth rates
of SPY, an exchange-traded fund that tracks the S&P 500 index, a last panel shows as many one-minute growth rates of
SPY as the panel of the first graph shows growth rates, the first ones of the SPY file, with the trading days joined
in order and a gray line at the start of each trading day after the first.

### Arguments
- `graphs::Vector`: the growth rates of the baseline market on each graph, as `pilot4baseline(...)` returns them.
- `spy::Vector{Vector{Float64}}`: the one-minute growth rates of SPY, one vector per trading day, as `pilot4spydays()`
  returns them; an empty vector leaves the SPY panel out.
- `path::String`: the path of the PNG file.

### Returns
- `Bool`: the value `true` when the function wrote the file, and `false` when `graphs` is empty.

### Example
```julia
pilot4ratesplot(pilot4baseline(folder, table), pilot4spydays(), joinpath(mktempdir(), "pilot4-rates.png"))
```
"""
function pilot4ratesplot(graphs::Vector, spy::Vector{Vector{Float64}}, path::String)::Bool

    # no graph gives no plot -
    if (isempty(graphs) == true)
        return false
    end

    # the colors of the graphs, and the largest size of a growth rate of the market that the panels show -
    swatches = palette(:default)
    reach = 0.0
    for graph in graphs
        for x in graph.trace
            if (isfinite(x) == true)
                reach = max(reach, abs(x))
            end
        end
    end

    # one panel for the baseline market on each graph -
    panels = []
    for c in eachindex(graphs)
        graph = graphs[c]
        swatch = swatches[mod1(c, length(swatches))]

        # the step of each growth rate of the trace, which ends at the last step of the window -
        laststep = last(graph.tracesteps)
        steps = collect((laststep - length(graph.trace) + 1):laststep)

        # draw the growth rates against the step -
        title = "baseline market, $(graphwords(graph.kind)), replicate $(graph.r): growth rates of steps " *
            "$(first(graph.tracesteps)) to $(laststep)"
        panel = plot(steps, graph.trace; label = "", color = swatch, linewidth = 1, xlabel = "step",
            ylabel = "growth rate per step", title = title, titlefontsize = 10, guidefontsize = 9)

        # the same vertical axis in every panel of the market -
        if (reach > 0.0)
            plot!(panel; ylims = (-1.05 * reach, 1.05 * reach))
        end
        push!(panels, panel)
    end

    # the panel of SPY: as many one-minute growth rates as the trace of the first graph, the trading days joined in
    # order, with a gray line at the start of each trading day after the first -
    if (isempty(spy) == false)
        trace = pilot4spytrace(spy, length(graphs[1].trace))
        minutes = collect(1:length(trace.rates))
        title = "SPY: the first $(length(trace.rates)) one-minute growth rates of the file, the trading days joined " *
            "in order\n(a gray line marks the start of a trading day)"
        panel = plot(minutes, trace.rates; label = "", color = :black, linewidth = 1,
            xlabel = "one-minute growth rate, in the order of the trading days", ylabel = "growth rate per minute",
            title = title, titlefontsize = 10, guidefontsize = 9)
        if (isempty(trace.starts) == false)
            vline!(panel, trace.starts .- 0.5; label = "", color = :gray, linewidth = 0.5)
        end
        push!(panels, panel)
    end

    # put the panels one above the other, and write the file -
    panelcount = length(panels)
    savefig(plot(panels...; layout = (panelcount, 1), size = (1100, 280 * panelcount), margin = 5Plots.mm,
        left_margin = 12Plots.mm), path)
    return true
end

"""
    pilot4distributionplot(graphs::Vector, spy::Vector{Vector{Float64}}, path::String) -> Bool

Write the plot of the distribution of the standardized growth rates, with a logarithmic vertical axis. The growth rate
of a step is the change in the logarithm of the price over the step, the volatility is the standard deviation of the
growth rates, and a standardized growth rate is a growth rate minus the mean, divided by the volatility, from
`pilot4standardized(...)`. The plot draws one point for each bin of the width 0.5 that holds a standardized growth
rate, at the density of `pilot4density(...)`: points in one color for the baseline market on each graph, over the steps
of the statistics of both replicates pooled, and black points for SPY, an exchange-traded fund that tracks the S&P 500
index, when `spy` holds its one-minute growth rates. The points are not joined, because a line between two bins far
apart in a tail would cross empty bins. A dashed line shows the density of the normal distribution. Fat tails show as
densities far above the normal density at large standardized growth rates. A graph whose growth rates have no
volatility above 0 is left out.

### Arguments
- `graphs::Vector`: the growth rates of the baseline market on each graph, as `pilot4baseline(...)` returns them.
- `spy::Vector{Vector{Float64}}`: the one-minute growth rates of SPY, one vector per trading day, as `pilot4spydays()`
  returns them; an empty vector leaves SPY out of the plot.
- `path::String`: the path of the PNG file.

### Returns
- `Bool`: the value `true` when the function wrote the file, and `false` when no graph and no SPY growth rate has a volatility
  above 0, or when `graphs` is empty.

### Example
```julia
pilot4distributionplot(pilot4baseline(folder, table), pilot4spydays(), joinpath(mktempdir(), "pilot4-distribution.png"))
```
"""
function pilot4distributionplot(graphs::Vector, spy::Vector{Vector{Float64}}, path::String)::Bool

    # no graph gives no plot -
    if (isempty(graphs) == true)
        return false
    end

    # the colors of the graphs, the width of a bin, and the steps of the statistics, for the title -
    swatches = palette(:default)
    width = 0.5
    statsteps = graphs[1].statsteps
    title = "standardized growth rates of the baseline market on each graph, steps $(first(statsteps)) to " *
        "$(last(statsteps)), both replicates pooled"
    if (isempty(spy) == false)
        title = title * ",\nand standardized one-minute growth rates of SPY"
    end
    panel = plot(; yscale = :log10,
        xlabel = "standardized growth rate: the growth rate minus the mean, divided by the volatility",
        ylabel = "density (logarithmic axis)", title = title, titlefontsize = 10, guidefontsize = 9,
        legend = :topright, legendfontsize = 8)

    # the densities that the plot shows, and the largest distance from 0 of a bin that the plot shows -
    shown = Float64[]
    reach = 0.0

    # the points of each graph whose growth rates have a volatility above 0 -
    for c in eachindex(graphs)
        density = pilot4density(pilot4standardized(graphs[c].days), width)
        if (isempty(density.centers) == false)
            swatch = swatches[mod1(c, length(swatches))]
            scatter!(panel, density.centers, density.densities; label = graphwords(graphs[c].kind),
                color = swatch, markersize = 4, markerstrokewidth = 0)
            append!(shown, density.densities)
            reach = max(reach, maximum(abs.(density.centers)))
        end
    end

    # the points of SPY -
    if (isempty(spy) == false)
        density = pilot4density(pilot4standardized(spy), width)
        if (isempty(density.centers) == false)
            scatter!(panel, density.centers, density.densities; label = "SPY, one-minute growth rates",
                color = :black, markersize = 3, markerstrokewidth = 0)
            append!(shown, density.densities)
            reach = max(reach, maximum(abs.(density.centers)))
        end
    end

    # no density gives no plot -
    if (isempty(shown) == true)
        return false
    end

    # the vertical axis, from half of the smallest density shown to twice the largest density shown or the peak of the
    # normal density -
    bottom = minimum(shown) / 2.0
    top = 2.0 * max(maximum(shown), 1.0 / sqrt(2.0 * pi))

    # the normal density over the bins that the plot shows, down to the bottom of the vertical axis -
    edge = sqrt(max(0.0, -2.0 * log(bottom * sqrt(2.0 * pi))))
    span = min(max(reach, width), edge)
    zs = collect(range(-span, span; length = 401))
    normal = exp.(-(zs .^ 2) ./ 2.0) ./ sqrt(2.0 * pi)
    plot!(panel, zs, normal; label = "normal density", color = :black, linestyle = :dash, linewidth = 1)
    plot!(panel; ylims = (bottom, top))

    # write the file -
    savefig(plot(panel; size = (1000, 650), margin = 6Plots.mm, left_margin = 10Plots.mm), path)
    return true
end

"""
    pilot4acfplot(graphs::Vector, spy::Vector{Vector{Float64}}, path::String) -> Bool

Write the plot of the autocorrelations against the lag. The growth rate of a step is the change in the logarithm of the
price over the step, and the autocorrelation at lag k is the correlation between the growth rates of two steps that lie
k steps apart, from `acftable(...)`, which pools the days and pairs two growth rates only inside one day. The left
panel shows the autocorrelation of the growth rates at lags 1 to 20, and the right panel shows the autocorrelation of
the absolute growth rates at lags 1 to 200. Each panel draws one line for the baseline market on each graph, over the
steps of the statistics of both replicates, one day per replicate, and one line for SPY, an exchange-traded fund that
tracks the S&P 500 index, when `spy` holds its one-minute growth rates. A lag counts steps for the market and minutes
for SPY. Dashed gray lines mark the limits of `isrealistic(...)`: a realistic market keeps the absolute autocorrelation
of the growth rates below 0.05 at lags 2 to 20, and the autocorrelation of the absolute growth rates above 0.05 at lag
10.

### Arguments
- `graphs::Vector`: the growth rates of the baseline market on each graph, as `pilot4baseline(...)` returns them.
- `spy::Vector{Vector{Float64}}`: the one-minute growth rates of SPY, one vector per trading day, as `pilot4spydays()`
  returns them; an empty vector leaves SPY out of the plot.
- `path::String`: the path of the PNG file.

### Returns
- `Bool`: the value `true` when the function wrote the file, and `false` when `graphs` is empty.

### Example
```julia
pilot4acfplot(pilot4baseline(folder, table), pilot4spydays(), joinpath(mktempdir(), "pilot4-autocorrelation.png"))
```
"""
function pilot4acfplot(graphs::Vector, spy::Vector{Vector{Float64}}, path::String)::Bool

    # no graph gives no plot -
    if (isempty(graphs) == true)
        return false
    end

    # the colors of the graphs, and the two panels -
    swatches = palette(:default)
    statsteps = graphs[1].statsteps
    steps = "baseline market, steps $(first(statsteps)) to $(last(statsteps)), both replicates"
    left = plot(; xlabel = "lag: steps for the market, minutes for SPY", ylabel = "autocorrelation of the growth rates",
        title = "autocorrelation of the growth rates, lags 1 to 20\n($(steps))", titlefontsize = 10,
        guidefontsize = 9, legend = :topright, legendfontsize = 8)
    right = plot(; xlabel = "lag: steps for the market, minutes for SPY",
        ylabel = "autocorrelation of the absolute growth rates",
        title = "autocorrelation of the absolute growth rates, lags 1 to 200\n($(steps))", titlefontsize = 10,
        guidefontsize = 9, legend = :topright, legendfontsize = 8)

    # one line for each graph in each panel -
    for c in eachindex(graphs)
        swatch = swatches[mod1(c, length(swatches))]
        words = graphwords(graphs[c].kind)
        acf = acftable(graphs[c].days; lags = 1:200)
        plot!(left, acf.lag[1:20], acf.acf[1:20]; label = words, color = swatch, linewidth = 1.5, marker = :circle,
            markersize = 3, markerstrokewidth = 0)
        plot!(right, acf.lag, acf.absacf; label = words, color = swatch, linewidth = 1.5)
    end

    # the line of SPY in each panel -
    if (isempty(spy) == false)
        acf = acftable(spy; lags = 1:200)
        plot!(left, acf.lag[1:20], acf.acf[1:20]; label = "SPY, one-minute growth rates", color = :black,
            linewidth = 1.5, marker = :circle, markersize = 3, markerstrokewidth = 0)
        plot!(right, acf.lag, acf.absacf; label = "SPY, one-minute growth rates", color = :black, linewidth = 1.5)
    end

    # the line at 0, and the limits of a realistic market -
    hline!(left, [0.0]; label = "", color = :gray, linewidth = 0.5)
    hline!(left, [-0.05, 0.05]; label = "±0.05, the bounds of a realistic market at lags 2 to 20", color = :gray,
        linestyle = :dash)
    hline!(right, [0.0]; label = "", color = :gray, linewidth = 0.5)
    hline!(right, [0.05]; label = "0.05, the lowest value of a realistic market at lag 10", color = :gray,
        linestyle = :dash)

    # put the panels side by side, and write the file -
    savefig(plot(left, right; layout = (1, 2), size = (1700, 600), margin = 6Plots.mm, left_margin = 10Plots.mm,
        bottom_margin = 10Plots.mm), path)
    return true
end

"""
    pilot4plots(folder::String, summary::DataFrame) -> Vector{String}

Write every plot of pilot 4 into the folder `joinpath(folder, "figs")`, from the baseline market on each graph of the
summary table: the growth rates over time of `pilot4ratesplot(...)` in the file `pilot4-rates.png`, the distribution
of the standardized growth rates of `pilot4distributionplot(...)` in the file `pilot4-distribution.png`, and the
autocorrelations against the lag of `pilot4acfplot(...)` in the file `pilot4-autocorrelation.png`. The growth rate of a
step is the change in the logarithm of the price over the step. The plots compare the market with the one-minute growth
rates of SPY, an exchange-traded fund that tracks the S&P 500 index, which `pilot4spydays()` reads from the file named
by the environment variable `SPY_ONE_MINUTE_FILE`; when the variable does not name an existing file, the plots show
the market alone, and `pilot4spydays()` logs one line that says so. A plot with nothing to show is not written.

### Arguments
- `folder::String`: the folder that holds one folder per case.
- `summary::DataFrame`: the summary table of `pilot4summary(...)`.

### Returns
- `Vector{String}`: the paths of the files that the function wrote.

### Example
```julia
paths = pilot4plots(folder, pilot4summary(folder, cases));
```

### Throws
- `ArgumentError`: when the folder of a baseline case of the summary table holds no file `done`, as
  `pilot4baseline(...)` throws, or when the table under the key `dataset` of the SPY file lacks the column `timestamp`
  or the column `close`, as `pilot4spydays()` throws.
- `BoundsError`: when the record of a baseline case holds fewer rows than the last step of its run, as
  `pilot4baseline(...)` throws.
- `KeyError`: when the SPY file holds no object under the key `dataset`, as `pilot4spydays()` throws.
- `FieldError`: when the object under the key `dataset` of the SPY file is not a table, as `pilot4spydays()` throws.
- `JLD2.InvalidDataException` or `EOFError`: when the SPY file is not a JLD2 file, as `pilot4spydays()` throws.
"""
function pilot4plots(folder::String, summary::DataFrame)::Vector{String}

    # the folder of the plot files -
    figs = joinpath(folder, "figs")
    mkpath(figs)

    # the growth rates of the baseline market on each graph, and the growth rates of SPY when the SPY file is set -
    graphs = pilot4baseline(folder, summary)
    spy = pilot4spydays()

    # the plot of the growth rates over time -
    paths = String[]
    path = joinpath(figs, "pilot4-rates.png")
    if (pilot4ratesplot(graphs, spy, path) == true)
        push!(paths, path)
    end

    # the plot of the distribution of the standardized growth rates -
    path = joinpath(figs, "pilot4-distribution.png")
    if (pilot4distributionplot(graphs, spy, path) == true)
        push!(paths, path)
    end

    # the plot of the autocorrelations against the lag -
    path = joinpath(figs, "pilot4-autocorrelation.png")
    if (pilot4acfplot(graphs, spy, path) == true)
        push!(paths, path)
    end

    return paths
end

"""
    main() -> Nothing

Run pilot 4 and print its verdict table. With the command-line argument `smoke`, the function runs the first 4 cases
of `pilot4cases(; side = 16, shrink = 100)` into a temporary folder and writes no result table. With no argument, the
function runs every case of `pilot4cases()` that is not done into `studies/pilots/output/pilot4/`, and writes
`pilot4-summary.csv` and `pilot4-verdict.csv` into `studies/pilots/results/`. In both runs, the runner reads the bins
of the social players every 100 steps, and the function then draws the plots of `pilot4plots(...)`, prints the
verdict table in full, and prints the line `pilot 4 finished`. The plots compare the market with SPY when the
environment variable `SPY_ONE_MINUTE_FILE` names the SPY file.

### Arguments
- None.

### Returns
- `Nothing`: the function writes the runs, the result tables, and the plots, and prints the verdict table.

### Example
```julia
main()
```

### Throws
- `ArgumentError`: when Julia runs on more than 10 threads, as `checkthreads()` throws, or when the command line holds
  an argument other than `smoke`, as `issmoke(...)` throws.
- Every error that the functions `runcases(...)`, `pilot4summary(...)`, `pilot4verdict(...)`, and `pilot4plots(...)`
  throw, for the reasons that the Throws sections of those functions give.
"""
function main()::Nothing

    # check the number of threads, because a pilot runs on at most 10 threads -
    checkthreads()

    # the cases and the folder of the runs: a smoke run with the argument smoke, the full pilot with no argument -
    smoke = issmoke(ARGS)
    if (smoke == true)
        cases = pilot4cases(; side = 16, shrink = 100)[1:4]
        folder = mktempdir()
    else
        cases = pilot4cases()
        folder = joinpath(@__DIR__, "output", "pilot4")
    end

    # run every case that is not done, with a row of the bins table every 100 steps -
    runcases(cases, folder; binevery = 100)

    # the summary table and the verdict table -
    table = pilot4summary(folder, cases)
    verdict = pilot4verdict(table)

    # write the two result tables, except in a smoke run -
    if (smoke == false)
        results = joinpath(@__DIR__, "results")
        mkpath(results)
        CSV.write(joinpath(results, "pilot4-summary.csv"), table)
        CSV.write(joinpath(results, "pilot4-verdict.csv"), verdict)
    end

    # draw the plots -
    pilot4plots(folder, table)

    # print the verdict table in full -
    show(stdout, verdict; allrows = true, allcols = true)
    println()
    println("pilot 4 finished")

    return nothing
end

if (abspath(PROGRAM_FILE) == @__FILE__)
    main()
end
