# ------------------------------------------------------------------------------------------------ #
# pilot3-size.jl
#
# Runs pilot 3, the volatility of the price against the size of the market.
#
# The market has one seat for each trader of a social graph. A seat keeps its place in the graph,
# and the player in a seat trades from it. A social player reads the intentions (Buy 1, Hold 0,
# Sell -1) that the traders its seat follows showed in the step before, and the bin of a social
# player is the sum of those intentions, rescaled to the range -4 to 4 and rounded. A price-sensitive
# player reads only the dealer's price, and each player is price-sensitive with the chance q and
# social otherwise. The policy of a player is the rule that gives a social player a signal, Buy,
# Hold, or Sell, for each bin it reads, and each player draws its policy from the entry mix, a
# distribution of policies. The conformity J of the entry mix favors the signal that has the sign of
# the bin, so that a social player moves with the traders it follows. The exit rule of the market
# says when a player leaves, and a new player takes the seat of each player who leaves. Under the
# exit rule "closed", no player leaves and no player enters, so the market is closed. Under the exit
# rule "empty", a player leaves when it owns no share or when its cash is below the dealer's price.
# Under the exit rule "turnover", the player in each seat leaves with the chance 0.001 in each step.
#
# The growth rate of a step is the change in the logarithm of the price over the step, and the
# volatility is the standard deviation of the growth rates. The Buy share and the Sell share of a
# step are the shares of social players who intend to buy and who intend to sell, and the net
# intention of a step is the Buy share minus the Sell share. When the players act independently of
# each other, the volatility falls in proportion to one over the square root of the number of
# traders, a slope of -1/2 on logarithmic axes, and the variance of the net intention times the
# number of social players stays the same at every size of the market. The pilot checks whether the
# volatility stops falling as the market grows when the conformity J is above 0, and whether the
# variance of the net intention times the number of social players, the scaled variance, grows with
# the market at some value of the conformity J. A scaled variance that grows with the market is the
# sign of a sharp boundary in the conformity J, a value of J at which the behavior of the market
# changes abruptly.
#
# Each case runs one phase of 10,000 steps with the lean h = 0, the setting of the entry mix that
# favors neither Buy nor Sell signals, and takes a snapshot of every player at the last step. The
# market of a case has 64 x 64, 128 x 128, 256 x 256, or 512 x 512 traders, and the chance q and the
# conformity J of a case hold for the whole run. The cases come in four blocks. The first three
# blocks use the chance q = 20/225 of the baseline settings: the closed market runs at J = 0, 1, 2,
# 3, 4, and 6, and the exit rules "empty" and "turnover" run at J = 0, 2, and 4. The price-sensitive
# players all read the same price, so the orders of the price-sensitive players do not average out
# as the market grows. The fourth block runs the closed market with no price-sensitive players,
# q = 0, at J = 0, 2, and 4, so that the closed market with q = 0 at J = 0 shows how the volatility
# falls when the players act independently of each other. Each block runs at each size on the
# preferential-attachment graph and on the grid, with replicates 1 and 2. The runner reads the bins
# of the social players every 100 steps.
#
# The script runs the 240 cases into `studies/pilots/output/pilot3/`, writes the summary table
# `pilot3-summary.csv` and the verdict table `pilot3-verdict.csv` into `studies/pilots/results/`,
# draws the plots into `studies/pilots/output/pilot3/figs/`, and prints the verdict table. A second
# start of the same command continues an interrupted run. Run the script from the repository root,
# on at most 10 threads:
#
#   julia -t 10 --project=studies --startup-file=no studies/pilots/pilot3-size.jl
#
# The argument `smoke` runs the first 8 cases at 16 x 16 and 32 x 32 traders, with a phase of 100
# steps, into a temporary folder, and writes no result table:
#
#   julia -t 4 --project=studies --startup-file=no studies/pilots/pilot3-size.jl smoke
#
# Functions (the shared helpers `windowrates`, `windowmean`, `binsmean`, `checkthreads`, `issmoke`,
# `checksavedcase`, `numberlabel`, `factorindex`, and `factorvalue` are in `studies/src/Pilots.jl`,
# and the measures `volatility`, `zeroshare`, `autocorrelation`, and `loglogslope` are in
# `studies/src/Measures.jl`):
#
#   pilot3cases(; side, shrink)                  the 240 cases of the pilot
#   pilot3case(factors, steps)                   one case, built from its factors
#   pilot3row(case, loaded)                      the summary row of one saved case
#   pilot3summary(folder, cases)                 the summary table, one row per case
#   pilot3positive(x)                            whether a value is a finite number above 0
#   pilot3means(summary)                         the means over the replicates, per exit rule, q, J, graph, size
#   pilot3sizes(means, rule, q, J, kind)         the sizes of one row of the verdict, with their means
#   pilot3slope(sizes)                           the slope of the log mean volatility against the log size
#   pilot3verdict(summary)                       the verdict table, one row per exit rule, q, J, and graph
#   pilot3graphwords(kind)                       the words that a plot uses for a graph
#   pilot3exitwords(rule)                        the words that a plot uses for an exit rule
#   pilot3qwords(q)                              the words that a plot uses for the chance q
#   pilot3logticks(low, high)                    the tick marks of a logarithmic axis, written in full
#   pilot3volatilityplot(summary, kind, path)    the plot of the volatility against the number of traders
#   pilot3varianceplot(summary, kind, path)      the plot of the scaled variance against J, closed market
#   pilot3plots(folder, summary)                 writes every plot and returns the paths of the files
#   main()                                       runs the pilot and prints the verdict table
# ------------------------------------------------------------------------------------------------ #

# load the study code, unless the test runner has already loaded it -
if (isdefined(Main, :baselinesettings) == false)
    include(joinpath(@__DIR__, "..", "Include.jl"))
end

# write the plots to files, with no window, on a computer with or without a display -
ENV["GKSwstype"] = "100"
using Plots

"""
    pilot3cases(; side::Int64 = 64, shrink::Int64 = 1) -> Vector

Return the 240 cases of pilot 3. Each case runs one phase of `div(10000, shrink)` steps with the lean h = 0, the
setting of the entry mix that favors neither Buy nor Sell signals, and takes a snapshot of every player at the last
step. The entry mix is the distribution from which every player draws its policy, the rule that gives a social
player a signal, Buy, Hold, or Sell, for each bin it reads. The bin of a social player is the sum of the intentions
(Buy 1, Hold 0, Sell -1) that the traders its seat follows showed in the step before, rescaled to the range -4 to 4
and rounded. A price-sensitive player reads only the dealer's price, and each player is price-sensitive with the
chance q. The market of a case has `side^2`, `(2 side)^2`, `(4 side)^2`, or `(8 side)^2` traders, and the chance q,
the conformity J, and the exit rule of a case hold for the whole run, so the settings of the case carry them. The
conformity J favors the signal that has the sign of the bin, and the exit rule says when a player leaves. The cases
come in four blocks, in this order:

- The exit rule `"closed"`, under which no player leaves, with the chance q = 20/225 of the baseline settings, at the
  conformity J = 0, 1, 2, 3, 4, and 6: 96 cases.
- The exit rule `"empty"`, under which a player leaves when it owns no share or when its cash is below the dealer's
  price, with the chance q = 20/225, at the conformity J = 0, 2, and 4: 48 cases.
- The exit rule `"turnover"`, under which the player in each seat leaves with the chance 0.001 of the baseline settings
  in each step, with the chance q = 20/225, at the conformity J = 0, 2, and 4: 48 cases.
- The exit rule `"closed"` with no price-sensitive players, the chance q = 0, at the conformity J = 0, 2, and 4:
  48 cases. The price-sensitive players all read the same price, so the orders of the price-sensitive players do not
  average out as the market grows. The fourth block removes the price-sensitive players, so that the closed market
  with q = 0 at J = 0 shows how the volatility falls when the players act independently of each other.

Within a block, the loops run over the conformity J, then the side from the smallest to the largest, the graph
`"preferential"` and `"grid"`, and the replicate r = 1 and 2, with the replicate innermost.

### Arguments
- `side::Int64`: the number of traders along one side of the square of traders of the smallest market; the default
  is `64`.
- `shrink::Int64`: the number that divides the number of steps of the phase, from 1 to 2500; the default is `1`.

### Returns
- `Vector`: the 240 cases, each a NamedTuple that `pilot3case(...)` builds.

### Example
```julia
cases = pilot3cases(; side = 16, shrink = 100);
cases[1].name     # "closed-J0-s16-preferential-r1"
cases[193].name   # "closed-q0-J0-s16-preferential-r1"
```

### Throws
- `ArgumentError`: when `shrink` is less than 1 or greater than 2500. The largest `shrink`, 2500, leaves a phase of 4
  steps, the shortest phase whose second quarter holds a growth rate.
"""
function pilot3cases(; side::Int64 = 64, shrink::Int64 = 1)::Vector

    # check that the phase keeps at least 4 steps, so that the second quarter of the run holds a growth rate -
    if (shrink < 1 || shrink > 2500)
        throw(ArgumentError("shrink must lie between 1 and 2500, but it is $(shrink)"))
    end
    steps = div(10000, shrink)

    # the four sides, smallest first, and the exit rule, the chance q, and the values of the conformity J of each
    # block; the fourth block has no price-sensitive players -
    sides = [side, 2 * side, 4 * side, 8 * side]
    blocks = [(exit = "closed", q = 20 / 225, conformities = [0.0, 1.0, 2.0, 3.0, 4.0, 6.0]),
        (exit = "empty", q = 20 / 225, conformities = [0.0, 2.0, 4.0]),
        (exit = "turnover", q = 20 / 225, conformities = [0.0, 2.0, 4.0]),
        (exit = "closed", q = 0.0, conformities = [0.0, 2.0, 4.0])]

    # one case for each block, conformity J, side, graph, and replicate, with the replicate innermost -
    cases = NamedTuple[]
    for block in blocks
        for J in block.conformities
            for caseside in sides
                for kind in ["preferential", "grid"]
                    for r in [1, 2]
                        factors = (exit = block.exit, q = block.q, J = J, side = caseside, traders = caseside^2,
                            kind = kind, r = r)
                        push!(cases, pilot3case(factors, steps))
                    end
                end
            end
        end
    end

    return cases
end

"""
    pilot3case(factors::NamedTuple, steps::Int64) -> NamedTuple

Return one case of pilot 3, built from its factors. The settings of the case are the baseline settings with the side
`factors.side`, the graph `factors.kind`, the exit rule `factors.exit`, the chance q set to `factors.q`, the
conformity J set to `factors.J`, and the graph seed and the market seed set to the replicate `factors.r`. The chance q
is the chance that a player is price-sensitive, a player who reads only the dealer's price. Every other setting,
including the lean h = 0 and the turnover chance 0.001, comes from `baselinesettings()`. The case runs one phase of
`steps` steps and takes a snapshot of every player at its last step. The name of the case joins with `-` the exit
rule, then `q0` for a case with no price-sensitive players (the chance q = 0), then the conformity J after `J`, the
side after `s`, the graph, and the replicate after `r`. A case with any other chance q carries no chance q in its name.

### Arguments
- `factors::NamedTuple`: the factors of the case, with the fields `exit`, `q`, `J`, `side`, `traders`, `kind`, and
  `r`.
- `steps::Int64`: the number of steps of the phase.

### Returns
- `NamedTuple`: the case, with the fields `name`, `settings`, `phases`, `snapshots`, and `factors`. The runner reads
  the first four fields, and the summary reads the field `factors`.

### Example
```julia
factors = (exit = "closed", q = 0.0, J = 2.0, side = 32, traders = 1024, kind = "grid", r = 2);
case = pilot3case(factors, 100);
case.name     # "closed-q0-J2-s32-grid-r2"
case.phases   # [(steps = 100,)]
```

### Throws
- `InexactError`: when the conformity J is a whole number outside the range of `Int64`, as `numberlabel(...)` throws.
"""
function pilot3case(factors::NamedTuple, steps::Int64)::NamedTuple

    # the settings: the baseline, the side, the graph, the exit rule, the chance q, the conformity J, and the seeds -
    settings = merge(baselinesettings(), (side = factors.side, kind = factors.kind, exit = factors.exit,
        pricesensitive = factors.q, conformity = factors.J))
    settings = withreplicate(settings, factors.r)

    # one phase, which keeps the lean h = 0 of the settings, and a snapshot at its last step -
    phases = [(steps = steps,)]
    snapshots = phaseends(phases)

    # the name joins the exit rule, q0 for a case with no price-sensitive players, the conformity J, the side, the
    # graph, and the replicate -
    parts = [factors.exit]
    if (factors.q == 0.0)
        push!(parts, "q0")
    end
    append!(parts, ["J" * numberlabel(factors.J), "s" * string(factors.side), factors.kind, "r" * string(factors.r)])
    name = join(parts, "-")

    return (name = name, settings = settings, phases = phases, snapshots = snapshots, factors = factors)
end

"""
    pilot3row(case::NamedTuple, loaded::NamedTuple) -> NamedTuple

Return the summary row of one saved case. The docstring of `pilot3summary(...)` describes each column of the row. The
function reads the value of step `k` from row `k` of the record, and the function `pilot3summary(...)` checks that
layout with `checksavedcase(...)` before each call of `pilot3row(...)`.

### Arguments
- `case::NamedTuple`: the case, with the fields `name` and `factors`, as `pilot3case(...)` builds it.
- `loaded::NamedTuple`: the saved run of the case, as `loadcase(...)` returns it.

### Returns
- `NamedTuple`: the summary row, with the fields `name`, the seven factors `exit`, `q`, `J`, `side`, `traders`, `kind`,
  and `r`, and the measures of the case.

### Example
```julia
folder = mktempdir();
case = pilot3cases(; side = 16, shrink = 100)[1];
runcases([case], folder; binevery = 100);
row = pilot3row(case, loadcase(joinpath(folder, case.name)));
```

### Throws
- `ArgumentError`: when no row of the bins table lies in the second half of the run, as `binsmean(...)` throws.
- `BoundsError`: when the record holds fewer rows than the last step of the run, as `windowrates(...)` throws.
"""
function pilot3row(case::NamedTuple, loaded::NamedTuple)::NamedTuple

    # the record, the prices, the bins table, and the last step of the run -
    record = loaded.record
    price = record.price
    bins = loaded.bins
    T = phaseends(loaded.phases)[end]

    # the second half and the second quarter of the run -
    secondhalf = (div(T, 2) + 1):T
    secondquarter = (div(T, 4) + 1):div(T, 2)

    # the volatility and the share of steps with no price change over the second half, and the volatility over the
    # second quarter; a model run is one day of growth rates -
    rates = windowrates(price, secondhalf)
    halfvolatility = volatility([rates])
    quartervolatility = volatility([windowrates(price, secondquarter)])
    flatshare = zeroshare([rates])

    # the net intention of each step of the second half, the Buy share minus the Sell share -
    net = record.buyshare[secondhalf] .- record.sellshare[secondhalf]

    # the mean, the population variance, and the mean absolute value of the net intention -
    netmean = mean(net)
    netvariance = mean((net .- netmean) .^ 2)
    netabsmean = mean(abs.(net))

    # the variance of the net intention times the number of social players at the last step -
    traders = case.factors.traders
    social = traders - record.pricesensitive[T]
    scaledvariance = netvariance * social

    # the autocorrelation of the net intention at lag 1 -
    netlag1 = autocorrelation(net, 1)

    # the mean of the Buy share plus the Sell share, and the mean nonzero share of the bins table, over the second
    # half -
    activity = windowmean(record.buyshare .+ record.sellshare, secondhalf)
    nonzero = binsmean(bins, :nonzero, secondhalf)

    # the price at the last step, and the lowest and the highest price of the run -
    pricefinal = price[T]
    pricemin = minimum(price[1:T])
    pricemax = maximum(price[1:T])

    # the shares of players who can buy and who can sell at the last step, and the players who left in the run -
    canbuyfinal = record.canbuy[T]
    cansellfinal = record.cansell[T]
    left = sum(record.left[1:T])

    # collect the row -
    factors = case.factors
    return (name = case.name, exit = factors.exit, q = factors.q, J = factors.J, side = factors.side, traders = traders,
        kind = factors.kind, r = factors.r, volatility = halfvolatility, volatilityearly = quartervolatility,
        zeros = flatshare, netmean = netmean, netvariance = netvariance, netabsmean = netabsmean,
        scaledvariance = scaledvariance, netlag1 = netlag1, activity = activity, nonzero = nonzero,
        pricefinal = pricefinal, pricemin = pricemin, pricemax = pricemax, canbuyfinal = canbuyfinal,
        cansellfinal = cansellfinal, left = left)
end

"""
    pilot3summary(folder::String, cases::Vector) -> DataFrame

Return the summary table of pilot 3, one row per case, read from the runs that `runcases(...)` saved into the folder
`folder`. Before the function reads a case, the function `checksavedcase(...)` checks that the saved settings and the
saved phases equal the settings and the phases of the case. T is the last step of the run, from `phaseends(...)`. The
second half of the run is the steps `div(T, 2) + 1` to T, and the second quarter of the run is the steps
`div(T, 4) + 1` to `div(T, 2)`. The growth rate of step `k` is the change in the logarithm of the price over step `k`,
and `windowrates(...)` returns the growth rates of a window. The Buy share and the Sell share of a step are the shares
of social players who intend to buy and who intend to sell, and the net intention of a step is the Buy share minus the
Sell share. A social player reads the traders its seat follows, and a price-sensitive player reads only the dealer's
price. The columns of the summary table are:

- `name`: the name of the case, which is also the name of its folder.
- `exit`, `q`, `J`, `side`, `traders`, `kind`, `r`: the factors of the case, from the field `factors` of the case: the
  exit rule, the chance q that a player is price-sensitive, the conformity J, the number of traders along one side of
  the square of traders, the number of traders `side^2`, the graph, and the replicate.
- `volatility`: the volatility over the second half, the standard deviation of the growth rates of the second half,
  `volatility([windowrates(price, w)])` with `w` the steps of the second half.
- `volatilityearly`: the volatility over the second quarter, the standard deviation of the growth rates of the second
  quarter.
- `zeros`: the share of the steps of the second half in which the price did not change, the `zeroshare(...)` of the
  growth rates of the second half.
- `netmean`, `netvariance`: the mean and the population variance of the net intention over the second half; the
  population variance divides the sum of the squared deviations from the mean by the number of steps.
- `netabsmean`: the mean of the absolute value of the net intention over the second half.
- `scaledvariance`: the variance `netvariance` times the number of social players at T, `traders` minus the record
  column `pricesensitive` at T. For social players who act independently of each other, the scaled variance is the
  same at every size of the market.
- `netlag1`: the autocorrelation of the net intention over the second half at lag 1, from `autocorrelation(...)`;
  `NaN` when the net intention does not vary.
- `activity`: the mean of the Buy share plus the Sell share over the second half.
- `nonzero`: the mean nonzero share, the share of social players who read a bin other than 0, over the rows of the
  bins table in the second half, from `binsmean(...)`. The bin of a social player is the sum of the intentions
  (Buy 1, Hold 0, Sell -1) that the traders its seat follows showed in the step before, rescaled to the range -4 to 4
  and rounded.
- `pricefinal`: the price at T.
- `pricemin`, `pricemax`: the lowest and the highest price of the run.
- `canbuyfinal`, `cansellfinal`: the share of players who have the cash for one share at the dealer's price, and the
  share of players who own at least one share, at T, the record columns `canbuy` and `cansell`.
- `left`: the number of players who left in the run.

### Arguments
- `folder::String`: the folder that holds one folder per case.
- `cases::Vector`: the cases, each with the fields `name`, `settings`, `phases`, and `factors`, as `pilot3cases(...)`
  returns them.

### Returns
- `DataFrame`: the summary table, one row per case, in the order of `cases`.

### Example
```julia
folder = mktempdir();
cases = pilot3cases(; side = 16, shrink = 100)[1:8];
runcases(cases, folder; binevery = 100);
table = pilot3summary(folder, cases);
```

### Throws
- `ArgumentError`: when the folder of a case holds no file `done`, as `loadcase(...)` throws; when the saved settings,
  the saved phases, or the record of a case do not match the case, as `checksavedcase(...)` throws; or when no row of
  the bins table of a case lies in the second half of the run, as `binsmean(...)` throws.
"""
function pilot3summary(folder::String, cases::Vector)::DataFrame

    # the summary table, with a column type for each column -
    table = DataFrame(name = String[], exit = String[], q = Float64[], J = Float64[], side = Int64[], traders = Int64[],
        kind = String[], r = Int64[], volatility = Float64[], volatilityearly = Float64[], zeros = Float64[],
        netmean = Float64[], netvariance = Float64[], netabsmean = Float64[], scaledvariance = Float64[],
        netlag1 = Float64[], activity = Float64[], nonzero = Float64[], pricefinal = Float64[], pricemin = Float64[],
        pricemax = Float64[], canbuyfinal = Float64[], cansellfinal = Float64[], left = Int64[])

    # read each case, check that its saved run matches it, and add its row -
    for case in cases
        loaded = loadcase(joinpath(folder, case.name))
        checksavedcase(loaded, case)
        push!(table, pilot3row(case, loaded))
    end

    return table
end

"""
    pilot3positive(x::Union{Missing, Real}) -> Bool

Return whether a value is a finite number above 0, the kind of value that has a logarithm and that a logarithmic axis
can show.

### Arguments
- `x::Union{Missing, Real}`: the value, for example a mean volatility.

### Returns
- `Bool`: `true` when `x` is a finite number above 0, and `false` when `x` is `missing`, `NaN`, infinite, 0, or below 0.

### Example
```julia
pilot3positive(0.01)   # true
pilot3positive(0.0)    # false
```
"""
function pilot3positive(x::Union{Missing, Real})::Bool

    # a missing value, NaN, or an infinite value has no place on a logarithmic axis -
    if (ismissing(x) == true)
        return false
    end
    if (isfinite(x) == false)
        return false
    end

    # a finite value has a logarithm when the value lies above 0 -
    if (x > 0)
        return true
    end
    return false
end

"""
    pilot3means(summary::DataFrame) -> DataFrame

Return the means over the replicates of the volatility and of the scaled variance: one row for each combination of
exit rule, chance q, conformity J, graph, and number of traders that the summary table holds, in the order in which
the combinations first appear in the summary table. The chance q is the chance that a player is price-sensitive, a
player who reads only the dealer's price. The mean of a combination runs over the replicates that the summary table
holds for that combination, so a combination with one replicate in the summary table has the value of that replicate.
The growth rate of a step is the change in the logarithm of the price over the step, and the volatility is the
standard deviation of the growth rates of the second half of the run. The net intention of a step is the Buy share
minus the Sell share, the share of social players who intend to buy minus the share who intend to sell, and the scaled
variance is the variance of the net intention over the second half times the number of social players at the last
step (see `pilot3summary(...)`).

### Arguments
- `summary::DataFrame`: a table with the columns `exit`, `q`, `J`, `kind`, `traders`, `r`, `volatility`, and
  `scaledvariance`, for example the summary table of `pilot3summary(...)`.

### Returns
- `DataFrame`: the table of means, with the columns `exit`, `q`, `J`, `kind`, `traders`, `volatility`, the mean of
  `volatility`, and `scaledvariance`, the mean of `scaledvariance`.

### Example
```julia
means = pilot3means(pilot3summary(folder, cases));
```

### Throws
- `ArgumentError`: when two rows of the summary table have the same factors, or when the summary table lacks one of
  the eight columns that the function reads.
"""
function pilot3means(summary::DataFrame)::DataFrame

    # the row of each combination of factors, with the key (exit, q, J, kind, traders, r), and the replicates of the
    # pilot; factorindex(...) rejects two rows with the same factors -
    index = factorindex(summary, [:exit, :q, :J, :kind, :traders, :r])
    replicates = sort(unique(summary.r))

    # the combinations of exit rule, chance q, conformity J, graph, and number of traders, in the order of the
    # summary -
    cells = Tuple{String, Float64, Float64, String, Int64}[]
    for k in 1:nrow(summary)
        cell = (String(summary.exit[k]), Float64(summary.q[k]), Float64(summary.J[k]), String(summary.kind[k]),
            Int64(summary.traders[k]))
        if ((cell in cells) == false)
            push!(cells, cell)
        end
    end

    # the table of means -
    means = DataFrame(exit = String[], q = Float64[], J = Float64[], kind = String[], traders = Int64[],
        volatility = Float64[], scaledvariance = Float64[])

    # one row for each combination: the means over the replicates that the summary table holds -
    for cell in cells
        (rule, q, J, kind, traders) = cell
        volatilities = Float64[]
        variances = Float64[]
        for r in replicates
            key = (rule, q, J, kind, traders, r)
            value = factorvalue(summary, index, key, :volatility)
            if (ismissing(value) == false)
                push!(volatilities, value)
                push!(variances, factorvalue(summary, index, key, :scaledvariance))
            end
        end
        push!(means, (exit = rule, q = q, J = J, kind = kind, traders = traders, volatility = mean(volatilities),
            scaledvariance = mean(variances)))
    end

    return means
end

"""
    pilot3sizes(means::DataFrame, rule::String, q::Float64, J::Float64, kind::String) -> NamedTuple

Return the sizes of one combination of exit rule, chance q, conformity J, and graph in the table of means, with the
mean volatility and the mean scaled variance at each size, smallest size first. A size is a number of traders, and the
table of means is the table of `pilot3means(...)`, which holds the means over the replicates. The chance q is the
chance that a player is price-sensitive.

### Arguments
- `means::DataFrame`: the table of means of `pilot3means(...)`.
- `rule::String`: the exit rule, for example `"closed"`.
- `q::Float64`: the chance q that a player is price-sensitive, for example `20 / 225` or `0.0`.
- `J::Float64`: the conformity J.
- `kind::String`: the graph, `"preferential"` or `"grid"`.

### Returns
- `NamedTuple`: the fields `traders`, the numbers of traders of the combination, smallest first; `volatility`, the mean
  volatility at each number of traders; and `scaledvariance`, the mean scaled variance at each number of traders. Each
  field is an empty vector when the table of means holds no row of the combination.

### Example
```julia
sizes = pilot3sizes(pilot3means(table), "closed", 20 / 225, 0.0, "grid");
sizes.traders   # [256, 1024]
```
"""
function pilot3sizes(means::DataFrame, rule::String, q::Float64, J::Float64, kind::String)::NamedTuple

    # the rows of the combination -
    traders = Int64[]
    volatilities = Float64[]
    variances = Float64[]
    for k in 1:nrow(means)
        if (means.exit[k] == rule && means.q[k] == q && means.J[k] == J && means.kind[k] == kind)
            push!(traders, means.traders[k])
            push!(volatilities, means.volatility[k])
            push!(variances, means.scaledvariance[k])
        end
    end

    # put the smallest number of traders first -
    order = sortperm(traders)

    return (traders = traders[order], volatility = volatilities[order], scaledvariance = variances[order])
end

"""
    pilot3slope(sizes::NamedTuple) -> Union{Missing, Float64}

Return the `loglogslope(...)` of the mean volatility against the number of traders for the sizes of one combination
of exit rule, chance q, conformity J, and graph, the exponent of a power law of the volatility in the number of
traders. Players who act independently of each other give the slope -1/2.

### Arguments
- `sizes::NamedTuple`: the sizes of one combination, with the fields `traders` and `volatility`, as `pilot3sizes(...)`
  returns them.

### Returns
- `Union{Missing, Float64}`: the slope, or `missing` when the combination has fewer than 2 sizes, or when the mean
  volatility of a size is not a finite number above 0.

### Example
```julia
pilot3slope((traders = [256, 1024], volatility = [0.02, 0.01]))   # -0.5
```
"""
function pilot3slope(sizes::NamedTuple)::Union{Missing, Float64}

    # a slope needs two sizes -
    if (length(sizes.traders) < 2)
        return missing
    end

    # a logarithm needs a mean volatility that is a finite number above 0 at every size -
    for value in sizes.volatility
        if (pilot3positive(value) == false)
            return missing
        end
    end

    return loglogslope(Float64.(sizes.traders), Float64.(sizes.volatility))
end

"""
    pilot3verdict(summary::DataFrame) -> DataFrame

Return the verdict table of pilot 3: one row for each combination of exit rule, chance q, conformity J, and graph that
the summary table holds, in the order in which the combinations first appear in the summary table. The chance q is the
chance that a player is price-sensitive, a player who reads only the dealer's price. A size is a number of traders.
The mean volatility and the mean scaled variance of a size are the means over the replicates that the summary table
holds at that size, from `pilot3means(...)`. The growth rate of a step is the change in the logarithm of the price
over the step, and the volatility is the standard deviation of the growth rates of the second half of the run. The
net intention of a step is the Buy share minus the Sell share, the share of social players who intend to buy minus the
share who intend to sell, and the scaled variance is the variance of the net intention over the second half times the
number of social players at the last step (see `pilot3summary(...)`). The columns of the verdict table are:

- `exit`, `q`, `J`, `kind`: the factors of the row, the exit rule, the chance q, the conformity J, and the graph.
- `sizes`: the number of sizes with at least one case of the row in the summary table.
- `slope`: the `pilot3slope(...)` of the row, the `loglogslope(...)` of the mean volatility against the number of
  traders, the exponent of a power law of the volatility in the number of traders. Players who act independently of
  each other give the slope -1/2. The slope is `missing` when the row has fewer than 2 sizes, or when the mean
  volatility of a size is not a finite number above 0.
- `slopebase`: the `slope` of the row with the conformity J = 0 and the same exit rule, chance q, and graph;
  `missing` when the summary table holds no case of the row at J = 0, or when the slope of the row at J = 0 is
  `missing`. A row at J = 0 has its own slope as its `slopebase`.
- `slopechange`: the difference `slope - slopebase`, the change that the conformity J makes to the slope; a value
  above 0 shows a volatility that falls more slowly with the number of traders than at J = 0, or that does not fall.
  The value is `missing` when `slope` or `slopebase` is `missing`.
- `volatility256`: the mean volatility at 65,536 traders, the market of 256 x 256 traders; `missing` when the summary
  table holds no case of the row at 65,536 traders.
- `varianceratio`: the mean scaled variance at the largest size of the row divided by the mean scaled variance at the
  smallest size of the row; `missing` when the row has fewer than 2 sizes, or when the mean scaled variance at the
  smallest size or at the largest size is not a finite number above 0.
- `stops`: the value `true` when `slope > -0.25`, that is, when the exponent of the fall of the volatility with the
  number of traders is less than half of the exponent 1/2 of players who act independently of each other, or when the
  volatility does not fall; `missing` when `slope` is `missing`.
- `grows`: the value `true` when `varianceratio > 4`, that is, when the scaled variance at the largest size is more
  than 4 times the scaled variance at the smallest size; `missing` when `varianceratio` is `missing`.
- `unsettled`: the value `true` when a case of the row has `volatilityearly > 2 * volatility`, a volatility over the
  second quarter of the run of more than twice the volatility over the second half, which shows that the market of
  that case was still settling after the second quarter of the run.
- `zerosmax`: the largest `zeros` among the cases of the row, the largest share of the steps of the second half in
  which the price did not change; a value near 1 shows a market in which trading stops.

### Arguments
- `summary::DataFrame`: a table with the columns `exit`, `q`, `J`, `kind`, `traders`, `r`, `volatility`,
  `volatilityearly`, `scaledvariance`, and `zeros`, for example the summary table of `pilot3summary(...)`.

### Returns
- `DataFrame`: the verdict table, with the columns `exit`, `q`, `J`, `kind`, `sizes`, `slope`, `slopebase`,
  `slopechange`, `volatility256`, `varianceratio`, `stops`, `grows`, `unsettled`, and `zerosmax`.

### Example
```julia
verdict = pilot3verdict(pilot3summary(folder, cases));
```

### Throws
- `ArgumentError`: when two rows of the summary table have the same factors, or when the summary table lacks one of
  the ten columns that the verdict reads.
"""
function pilot3verdict(summary::DataFrame)::DataFrame

    # the means over the replicates of each exit rule, chance q, conformity J, graph, and number of traders -
    means = pilot3means(summary)

    # the combinations of exit rule, chance q, conformity J, and graph, in the order of the summary -
    combinations = Tuple{String, Float64, Float64, String}[]
    for k in 1:nrow(summary)
        combination = (String(summary.exit[k]), Float64(summary.q[k]), Float64(summary.J[k]), String(summary.kind[k]))
        if ((combination in combinations) == false)
            push!(combinations, combination)
        end
    end

    # the verdict table; every column that needs two sizes, a row at J = 0, or a case at 65,536 traders can be
    # missing -
    verdict = DataFrame(exit = String[], q = Float64[], J = Float64[], kind = String[], sizes = Int64[],
        slope = Union{Missing, Float64}[], slopebase = Union{Missing, Float64}[],
        slopechange = Union{Missing, Float64}[], volatility256 = Union{Missing, Float64}[],
        varianceratio = Union{Missing, Float64}[], stops = Union{Missing, Bool}[], grows = Union{Missing, Bool}[],
        unsettled = Bool[], zerosmax = Float64[])

    # one row for each combination -
    for combination in combinations

        # the factors of the combination; rule is the exit rule -
        (rule, q, J, kind) = combination

        # the sizes of the combination with their means, smallest size first, and the slope of the log mean
        # volatility against the log number of traders -
        sizes = pilot3sizes(means, rule, q, J, kind)
        slope = pilot3slope(sizes)

        # the slope of the row with J = 0 and the same exit rule, chance q, and graph, and the change from it -
        slopebase = pilot3slope(pilot3sizes(means, rule, q, 0.0, kind))
        slopechange = missing
        if (ismissing(slope) == false && ismissing(slopebase) == false)
            slopechange = slope - slopebase
        end

        # the mean volatility at 65,536 traders, the market of 256 x 256 traders -
        volatility256 = missing
        for s in eachindex(sizes.traders)
            if (sizes.traders[s] == 65536)
                volatility256 = sizes.volatility[s]
            end
        end

        # the mean scaled variance at the largest size over the mean scaled variance at the smallest size, when the
        # combination has at least two sizes and both sizes have a mean scaled variance that is a finite number above
        # 0 -
        varianceratio = missing
        if (length(sizes.traders) >= 2 && pilot3positive(sizes.scaledvariance[1]) == true &&
            pilot3positive(sizes.scaledvariance[end]) == true)
            varianceratio = sizes.scaledvariance[end] / sizes.scaledvariance[1]
        end

        # stops: the volatility falls with an exponent below half of the exponent 1/2 of players who act
        # independently of each other, or does not fall -
        stops = missing
        if (ismissing(slope) == false)
            stops = slope > -0.25
        end

        # grows: the scaled variance grows more than 4 times from the smallest to the largest size -
        grows = missing
        if (ismissing(varianceratio) == false)
            grows = varianceratio > 4.0
        end

        # unsettled and the largest share of steps with no price change, from the cases of the combination -
        unsettled = false
        shares = Float64[]
        for k in 1:nrow(summary)
            if (summary.exit[k] == rule && summary.q[k] == q && summary.J[k] == J && summary.kind[k] == kind)
                if (summary.volatilityearly[k] > 2.0 * summary.volatility[k])
                    unsettled = true
                end
                push!(shares, summary.zeros[k])
            end
        end
        zerosmax = maximum(shares)

        # collect the row -
        push!(verdict, (exit = rule, q = q, J = J, kind = kind, sizes = length(sizes.traders), slope = slope,
            slopebase = slopebase, slopechange = slopechange, volatility256 = volatility256,
            varianceratio = varianceratio, stops = stops, grows = grows, unsettled = unsettled, zerosmax = zerosmax))
    end

    return verdict
end

"""
    pilot3graphwords(kind::String) -> String

Return the words that a plot title uses for a graph of pilot 3.

### Arguments
- `kind::String`: the graph, `"preferential"` or `"grid"`.

### Returns
- `String`: the words of the graph, `"preferential-attachment graph"` or `"grid graph"`; any other graph comes back
  unchanged.

### Example
```julia
pilot3graphwords("grid")   # "grid graph"
```
"""
function pilot3graphwords(kind::String)::String

    # the words of each graph of the pilot -
    if (kind == "preferential")
        return "preferential-attachment graph"
    elseif (kind == "grid")
        return "grid graph"
    end

    # any other graph keeps its name -
    return kind
end

"""
    pilot3exitwords(rule::String) -> String

Return the words that a plot title uses for an exit rule of pilot 3. The exit rule of a market says when a player
leaves.

### Arguments
- `rule::String`: the exit rule, `"closed"`, `"empty"`, or `"turnover"`.

### Returns
- `String`: the words of the exit rule, `"closed market, no player leaves"`, `"a player leaves when it owns no share
  or its cash is below the price"`, or `"random turnover, a player leaves with the chance 0.001 in each step"`; any
  other exit rule comes back unchanged.

### Example
```julia
pilot3exitwords("closed")   # "closed market, no player leaves"
```
"""
function pilot3exitwords(rule::String)::String

    # the words of each exit rule of the pilot -
    if (rule == "closed")
        return "closed market, no player leaves"
    elseif (rule == "empty")
        return "a player leaves when it owns no share or its cash is below the price"
    elseif (rule == "turnover")
        return "random turnover, a player leaves with the chance 0.001 in each step"
    end

    # any other exit rule keeps its name -
    return rule
end

"""
    pilot3qwords(q::Float64) -> String

Return the words that a plot title uses for the chance q that a player is price-sensitive, a player who reads only the
dealer's price. The words write the chance q as a number of players per 225 players, rounded to a whole number.

### Arguments
- `q::Float64`: the chance q that a player is price-sensitive.

### Returns
- `String`: `"no price-sensitive players"` for the chance q = 0, and for example `"each player is price-sensitive
  with the chance 20/225"` for the chance q = 20/225.

### Example
```julia
pilot3qwords(0.0)        # "no price-sensitive players"
pilot3qwords(20 / 225)   # "each player is price-sensitive with the chance 20/225"
```

### Throws
- `InexactError`: when 225 q is not finite or lies outside the range of `Int64`.
"""
function pilot3qwords(q::Float64)::String

    # the chance q = 0 leaves no price-sensitive player -
    if (q == 0.0)
        return "no price-sensitive players"
    end

    # any other chance q, as a number of players per 225 players -
    return "each player is price-sensitive with the chance $(round(Int64, 225 * q))/225"
end

"""
    pilot3logticks(low::Float64, high::Float64) -> NamedTuple

Return the tick marks of a logarithmic axis that shows the values from `low` to `high`. The tick marks are the numbers
1, 2, and 5 times a power of 10, from the largest such number below `low` to the smallest such number above `high`, so
that the axis holds at least two tick marks and no value lies on the edge of the axis. Each label writes its number in
full, as `numberlabel(...)` writes it, in place of the power of 10 that a logarithmic axis writes by default.

### Arguments
- `low::Float64`: the smallest value that the axis shows, a finite number above 0.
- `high::Float64`: the largest value that the axis shows, a finite number at or above `low`.

### Returns
- `NamedTuple`: the fields `ticks`, the numbers of the tick marks, smallest first; `labels`, the text of each tick
  mark; and `limits`, the range of the axis, from the first to the last tick mark.

### Example
```julia
axis = pilot3logticks(0.0012, 0.0031);
axis.ticks    # [0.001, 0.002, 0.005]
axis.limits   # (0.001, 0.005)
```

### Throws
- `DomainError`: when `low` or `high` is below 0, because a number below 0 has no logarithm.
- `InexactError`: when `low` or `high` is 0, infinite, or `NaN`, because the power of 10 of such a value is not a whole
  number.
"""
function pilot3logticks(low::Float64, high::Float64)::NamedTuple

    # the candidates: 1, 2, and 5 times each power of 10, from one power below low to one power above high -
    candidates = Float64[]
    for power in (floor(Int64, log10(low)) - 1):(ceil(Int64, log10(high)) + 1)
        for mantissa in [1.0, 2.0, 5.0]
            push!(candidates, round(mantissa * 10.0^power; sigdigits = 1))
        end
    end

    # the largest candidate below low, and the smallest candidate above high -
    bottom = candidates[1]
    for value in candidates
        if (value < low)
            bottom = value
        end
    end
    top = candidates[end]
    for value in reverse(candidates)
        if (value > high)
            top = value
        end
    end

    # every candidate from the bottom to the top of the axis, with its label -
    ticks = Float64[]
    labels = String[]
    for value in candidates
        if (value >= bottom && value <= top)
            push!(ticks, value)
            push!(labels, numberlabel(value))
        end
    end

    return (ticks = ticks, labels = labels, limits = (bottom, top))
end

"""
    pilot3volatilityplot(summary::DataFrame, kind::String, path::String) -> Bool

Write the plot of the volatility against the number of traders for one graph, on logarithmic axes. The growth rate of a
step is the change in the logarithm of the price over the step, and the volatility is the standard deviation of the
growth rates of the second half of the run, the column `volatility` of the summary table. The chance q is the chance
that a player is price-sensitive, a player who reads only the dealer's price, and the closed market is the market of
the exit rule `"closed"`, in which no player leaves. The plot has one panel for each of these markets with a case on
the graph `kind` in the summary table, in this order: the closed market with the chance q = 20/225, the closed market
with no price-sensitive players (the chance q = 0), the exit rule `"empty"` with the chance q = 20/225, and the exit
rule `"turnover"` with the chance q = 20/225. The panels fill two columns, row by row. Each panel draws one line for
each conformity J, through the mean volatility over the replicates at each number of traders from `pilot3means(...)`,
and a small point for the volatility of each replicate. The color of a line names its conformity J, the same in every
panel. A dashed line of slope -1/2 starts at the first point of the line with the smallest conformity J of the panel
and marks the fall of the volatility for players who act independently of each other. The horizontal axis has a tick
mark at each number of traders. The panels share the tick marks of `pilot3logticks(...)` on the vertical axis, so
that the levels and the slopes of the panels compare directly. A value that is not a finite number above 0 is left
out of the plot, because a logarithmic axis cannot show it, and a panel with no value to show is left out.

### Arguments
- `summary::DataFrame`: a table with the columns `exit`, `q`, `J`, `kind`, `traders`, `r`, `volatility`, and
  `scaledvariance`, for example the summary table of `pilot3summary(...)`.
- `kind::String`: the graph, `"preferential"` or `"grid"`.
- `path::String`: the path of the PNG file.

### Returns
- `Bool`: `true` when the function wrote the file, and `false` when the summary table holds no volatility above 0 on
  the graph `kind`.

### Example
```julia
pilot3volatilityplot(table, "grid", joinpath(mktempdir(), "pilot3-volatility-grid.png"))
```

### Throws
- `ArgumentError`: when two rows of the summary table have the same factors, or when the summary table lacks one of
  the eight columns that the plot reads, as `pilot3means(...)` throws.
"""
function pilot3volatilityplot(summary::DataFrame, kind::String, path::String)::Bool

    # the means over the replicates, the values of the conformity J of the summary table, smallest first, and the
    # colors of the lines -
    means = pilot3means(summary)
    conformities = sort(unique(Float64.(means.J)))
    swatches = palette(:default)

    # the markets of the panels: the closed market with and without price-sensitive players, then the two open
    # markets -
    markets = [(exit = "closed", q = 20 / 225), (exit = "closed", q = 0.0), (exit = "empty", q = 20 / 225),
        (exit = "turnover", q = 20 / 225)]

    # one panel for each market with a value to show, and the volatilities that the kept panels show -
    panels = []
    keptys = Float64[]
    for market in markets
        title = "$(pilot3graphwords(kind)),\n$(pilot3exitwords(market.exit)),\n$(pilot3qwords(market.q))"
        panel = plot(; xscale = :log10, yscale = :log10, xlabel = "number of traders",
            ylabel = "volatility over the second half of the run\n(standard deviation of the growth rates)",
            title = title, titlefontsize = 10, guidefontsize = 9, legend = :outerright, legendfontsize = 8)

        # the numbers of traders and the volatilities that the panel shows, and the first point of the line with the
        # smallest J -
        shownxs = Float64[]
        shownys = Float64[]
        anchorx = 0.0
        anchory = 0.0
        lines = 0

        # one line for each conformity J, in the same color in every panel -
        for c in eachindex(conformities)
            J = conformities[c]
            swatch = swatches[mod1(c, length(swatches))]

            # the mean volatility at each number of traders, smallest first, when the mean is a finite number above 0 -
            sizes = pilot3sizes(means, market.exit, market.q, J, kind)
            xs = Float64[]
            ys = Float64[]
            for s in eachindex(sizes.traders)
                if (pilot3positive(sizes.volatility[s]) == true)
                    push!(xs, sizes.traders[s])
                    push!(ys, sizes.volatility[s])
                end
            end

            # the volatility of each replicate, when it is a finite number above 0 -
            pointxs = Float64[]
            pointys = Float64[]
            for k in 1:nrow(summary)
                if (summary.exit[k] == market.exit && summary.q[k] == market.q && summary.kind[k] == kind &&
                    summary.J[k] == J && pilot3positive(summary.volatility[k]) == true)
                    push!(pointxs, summary.traders[k])
                    push!(pointys, summary.volatility[k])
                end
            end

            # draw the line of the means and the points of the replicates -
            if (isempty(xs) == false)
                plot!(panel, xs, ys; label = "conformity J = $(numberlabel(J))", color = swatch, linewidth = 2,
                    marker = :circle, markersize = 4, markerstrokewidth = 0)
                if (lines == 0)
                    anchorx = xs[1]
                    anchory = ys[1]
                end
                lines += 1
                append!(shownxs, xs)
                append!(shownys, ys)
            end
            if (isempty(pointxs) == false)
                scatter!(panel, pointxs, pointys; label = "", color = swatch, markersize = 2, markerstrokewidth = 0)
                append!(shownxs, pointxs)
                append!(shownys, pointys)
            end
        end

        # a panel with no line has nothing to show -
        if (lines == 0)
            continue
        end

        # the guide line of slope -1/2 from the first point of the line with the smallest J to the largest number of
        # traders of the panel, and the legend entry of the small points -
        guidexs = [minimum(shownxs), maximum(shownxs)]
        guideys = anchory .* (guidexs ./ anchorx) .^ (-0.5)
        plot!(panel, guidexs, guideys; label = "slope −1/2, independent traders", color = :black, linestyle = :dash)
        append!(shownys, guideys)
        scatter!(panel, [NaN], [NaN]; label = "small points: each replicate", color = :gray, markersize = 2,
            markerstrokewidth = 0)

        # a tick mark at each number of traders of the panel, each written in full -
        ticks = sort(unique(shownxs))
        labels = String[]
        for tick in ticks
            push!(labels, string(Int64(tick)))
        end
        plot!(panel; xticks = (ticks, labels), xlims = (minimum(ticks) / 1.5, maximum(ticks) * 1.5))

        # keep the panel and the volatilities that the panel shows -
        push!(panels, panel)
        append!(keptys, shownys)
    end

    # no panel: the summary table holds no volatility above 0 on this graph -
    if (isempty(panels) == true)
        return false
    end

    # the same tick marks at 1, 2, and 5 times a power of 10 on the volatility axis of every panel, each written in
    # full, so that the levels and the slopes of the panels compare directly -
    axis = pilot3logticks(minimum(keptys), maximum(keptys))
    for panel in panels
        plot!(panel; yticks = (axis.ticks, axis.labels), ylims = axis.limits)
    end

    # two columns of panels, filled row by row; an empty frame fills the last place of an odd number of panels -
    panelcount = length(panels)
    columns = min(panelcount, 2)
    rows = cld(panelcount, 2)
    if (rows * columns > panelcount)
        push!(panels, plot(; framestyle = :none, legend = false, grid = false))
    end

    # write the file -
    savefig(plot(panels...; layout = (rows, columns), size = (900 * columns, 560 * rows), margin = 6Plots.mm,
        left_margin = 12Plots.mm), path)
    return true
end

"""
    pilot3varianceplot(summary::DataFrame, kind::String, path::String) -> Bool

Write the plot of the scaled variance against the conformity J for the closed market on one graph, with a logarithmic
vertical axis. The net intention of a step is the Buy share minus the Sell share, the share of social players who
intend to buy minus the share who intend to sell. The scaled variance is the variance of the net intention over the
second half of the run times the number of social players at the last step, the column `scaledvariance` of the
summary table, and the closed market is the market of the exit rule `"closed"`, in which no player leaves. The plot
has one panel for each chance q with a case of the closed market on the graph `kind` in the summary table, side by
side: the chance q = 20/225 that a player is price-sensitive, then no price-sensitive players (the chance q = 0). Each
panel draws one line for each number of traders, through the mean scaled variance over the replicates at each
conformity J from `pilot3means(...)`, and a small point for the scaled variance of each replicate. For social players
who act independently of each other, the lines of the different numbers of traders lie on top of each other. A scaled
variance that grows with the number of traders at some conformity J, with the line of a larger market above the line
of a smaller market, is the sign of a sharp boundary in J, a value of J at which the behavior of the market changes
abruptly. The panels share the tick marks of `pilot3logticks(...)` on the vertical axis, so that their values compare
directly. A value that is not a finite number above 0 is left out of the plot, because a logarithmic axis cannot show
it.

### Arguments
- `summary::DataFrame`: a table with the columns `exit`, `q`, `J`, `kind`, `traders`, `r`, `volatility`, and
  `scaledvariance`, for example the summary table of `pilot3summary(...)`.
- `kind::String`: the graph, `"preferential"` or `"grid"`.
- `path::String`: the path of the PNG file.

### Returns
- `Bool`: `true` when the function wrote the file, and `false` when the summary table holds no scaled variance above
  0 of the closed market on the graph `kind`.

### Example
```julia
pilot3varianceplot(table, "grid", joinpath(mktempdir(), "pilot3-scaledvariance-grid.png"))
```

### Throws
- `ArgumentError`: when two rows of the summary table have the same factors, or when the summary table lacks one of
  the eight columns that the plot reads, as `pilot3means(...)` throws.
"""
function pilot3varianceplot(summary::DataFrame, kind::String, path::String)::Bool

    # the means over the replicates, the numbers of traders of the summary table, smallest first, and the colors of
    # the lines -
    means = pilot3means(summary)
    sizes = sort(unique(Int64.(means.traders)))
    swatches = palette(:default)

    # one panel for each chance q with a value to show, and the scaled variances that the kept panels show -
    panels = []
    keptys = Float64[]
    for q in [20 / 225, 0.0]
        title = "$(pilot3graphwords(kind)), $(pilot3exitwords("closed")),\n$(pilot3qwords(q))"
        panel = plot(; yscale = :log10, xlabel = "conformity J",
            ylabel = "variance of the net intention over the second half\ntimes the number of social players",
            title = title, titlefontsize = 10, guidefontsize = 9, legend = :outerright, legendfontsize = 8)

        # one line for each number of traders, in the color of its place among the numbers of traders, and the scaled
        # variances that the panel shows -
        lines = 0
        shownys = Float64[]
        for c in eachindex(sizes)
            traders = sizes[c]
            swatch = swatches[mod1(c, length(swatches))]

            # the mean scaled variance at each conformity J of the closed market, when it is a finite number above 0 -
            xs = Float64[]
            ys = Float64[]
            for k in 1:nrow(means)
                if (means.exit[k] == "closed" && means.q[k] == q && means.kind[k] == kind &&
                    means.traders[k] == traders && pilot3positive(means.scaledvariance[k]) == true)
                    push!(xs, means.J[k])
                    push!(ys, means.scaledvariance[k])
                end
            end
            order = sortperm(xs)
            xs = xs[order]
            ys = ys[order]

            # the scaled variance of each replicate, when it is a finite number above 0 -
            pointxs = Float64[]
            pointys = Float64[]
            for k in 1:nrow(summary)
                if (summary.exit[k] == "closed" && summary.q[k] == q && summary.kind[k] == kind &&
                    summary.traders[k] == traders && pilot3positive(summary.scaledvariance[k]) == true)
                    push!(pointxs, summary.J[k])
                    push!(pointys, summary.scaledvariance[k])
                end
            end

            # draw the line of the means and the points of the replicates -
            if (isempty(xs) == false)
                plot!(panel, xs, ys; label = "$(traders) traders", color = swatch, linewidth = 2, marker = :circle,
                    markersize = 4, markerstrokewidth = 0)
                lines += 1
                append!(shownys, ys)
            end
            if (isempty(pointxs) == false)
                scatter!(panel, pointxs, pointys; label = "", color = swatch, markersize = 2, markerstrokewidth = 0)
                append!(shownys, pointys)
            end
        end

        # keep a panel with at least one line, with the legend entry of the small points, and the scaled variances
        # that the panel shows; the points of a panel with no line stay out of the vertical axis -
        if (lines > 0)
            scatter!(panel, [NaN], [NaN]; label = "small points: each replicate", color = :gray, markersize = 2,
                markerstrokewidth = 0)
            push!(panels, panel)
            append!(keptys, shownys)
        end
    end

    # no panel: the summary table holds no scaled variance above 0 of the closed market on this graph -
    if (isempty(panels) == true)
        return false
    end

    # the same tick marks at 1, 2, and 5 times a power of 10 on the vertical axis of every panel, each written in
    # full -
    axis = pilot3logticks(minimum(keptys), maximum(keptys))
    for panel in panels
        plot!(panel; yticks = (axis.ticks, axis.labels), ylims = axis.limits)
    end

    # put the panels side by side, and write the file -
    panelcount = length(panels)
    savefig(plot(panels...; layout = (1, panelcount), size = (950 * panelcount, 580), margin = 6Plots.mm,
        left_margin = 12Plots.mm), path)
    return true
end

"""
    pilot3plots(folder::String, summary::DataFrame) -> Vector{String}

Write every plot of pilot 3 into the folder `joinpath(folder, "figs")`: for the preferential-attachment graph and for
the grid, the plot of the volatility against the number of traders of `pilot3volatilityplot(...)`, in the file
`pilot3-volatility-<graph>.png`, and the plot of the scaled variance against the conformity J of the closed market of
`pilot3varianceplot(...)`, in the file `pilot3-scaledvariance-<graph>.png`. A plot with no value to show is not
written.

### Arguments
- `folder::String`: the folder that holds one folder per case.
- `summary::DataFrame`: the summary table of `pilot3summary(...)`.

### Returns
- `Vector{String}`: the paths of the files that the function wrote.

### Example
```julia
paths = pilot3plots(folder, pilot3summary(folder, cases));
```

### Throws
- `ArgumentError`: when two rows of the summary table have the same factors, or when the summary table lacks a column
  that a plot reads, as `pilot3volatilityplot(...)` and `pilot3varianceplot(...)` throw.
"""
function pilot3plots(folder::String, summary::DataFrame)::Vector{String}

    # the folder of the plot files -
    figs = joinpath(folder, "figs")
    mkpath(figs)

    # the volatility plot and the scaled-variance plot of each graph -
    paths = String[]
    for kind in ["preferential", "grid"]
        path = joinpath(figs, "pilot3-volatility-$(kind).png")
        if (pilot3volatilityplot(summary, kind, path) == true)
            push!(paths, path)
        end
        path = joinpath(figs, "pilot3-scaledvariance-$(kind).png")
        if (pilot3varianceplot(summary, kind, path) == true)
            push!(paths, path)
        end
    end

    return paths
end

"""
    main() -> Nothing

Run pilot 3 and print its verdict table. With the command-line argument `smoke`, the function runs the first 8 cases
of `pilot3cases(; side = 16, shrink = 100)` into a temporary folder and writes no result table. With no argument,
the function runs every case of `pilot3cases()` that is not done into `studies/pilots/output/pilot3/`, and writes
`pilot3-summary.csv` and `pilot3-verdict.csv` into `studies/pilots/results/`. In both runs, the runner reads the bins
of the social players every 100 steps, and the function then draws the plots of `pilot3plots(...)`, prints the
verdict table in full, and prints the line `pilot 3 finished`.

### Arguments
- None.

### Returns
- `Nothing`: the function writes the runs, the result tables, and the plots, and prints the verdict table.

### Example
```julia
main()
```

### Throws
- `ArgumentError`: when Julia runs on more than 10 threads, as `checkthreads()` throws; when the command line holds
  an argument other than `smoke`, as `issmoke(...)` throws; and in every case in which `runcases(...)`,
  `pilot3summary(...)`, or `pilot3plots(...)` throws.
"""
function main()

    # check the number of threads, because a pilot runs on at most 10 threads -
    checkthreads()

    # the cases and the folder of the runs: a smoke run with the argument smoke, the full pilot with no argument -
    smoke = issmoke(ARGS)
    if (smoke == true)
        cases = pilot3cases(; side = 16, shrink = 100)[1:8]
        folder = mktempdir()
    else
        cases = pilot3cases()
        folder = joinpath(@__DIR__, "output", "pilot3")
    end

    # run every case that is not done, with a row of the bins table every 100 steps -
    runcases(cases, folder; binevery = 100)

    # the summary table and the verdict table -
    table = pilot3summary(folder, cases)
    verdict = pilot3verdict(table)

    # write the two result tables, except in a smoke run -
    if (smoke == false)
        results = joinpath(@__DIR__, "results")
        mkpath(results)
        CSV.write(joinpath(results, "pilot3-summary.csv"), table)
        CSV.write(joinpath(results, "pilot3-verdict.csv"), verdict)
    end

    # draw the plots -
    pilot3plots(folder, table)

    # print the verdict table in full -
    show(stdout, verdict; allrows = true, allcols = true)
    println()
    println("pilot 3 finished")

    return nothing
end

if (abspath(PROGRAM_FILE) == @__FILE__)
    main()
end
