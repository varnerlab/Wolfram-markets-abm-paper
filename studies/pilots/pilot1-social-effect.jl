# ------------------------------------------------------------------------------------------------ #
# pilot1-social-effect.jl
#
# Runs pilot 1, the social effect when traders leave when empty.
#
# The market has one seat for each trader of a social graph. A seat keeps its place in the graph,
# and the player in a seat trades from it; a new player takes the seat of each player who leaves. A
# social player reads the intentions (Buy 1, Hold 0, Sell -1) that the traders its seat follows
# showed in the step before, and a price-sensitive player reads only the dealer's price. The bin of a
# social player is the sum of those intentions, rescaled to the range -4 to 4 and rounded. The policy
# of a player is the rule that gives a social player a signal, Buy, Hold, or Sell, for each bin it
# reads. The signals move the player along a ladder of hidden colors, and the player intends to buy
# at the top of the ladder and to sell at the bottom. Each new player draws its policy from the entry
# mix, a distribution of policies with three settings: the lean h favors Buy signals when h > 0 and
# Sell signals when h < 0; the conformity J favors the signal that has the sign of the bin, so that a
# social player moves with the traders it follows; and the Hold preference μ favors Hold signals
# when μ > 0.
#
# The social effect of the conformity J is the change that J makes to the crash or the bubble that a
# lean h causes. A throwaway check found that the conformity J changes a crash or a bubble under
# random turnover and changes nothing when traders leave when empty. The pilot checks whether the
# finding of the throwaway check holds at 256 x 256 traders, and whether the reason is that too few
# traders show Buy or Sell for a social player to read a bin other than 0.
#
# Each case runs 10,000 steps with the lean h = 0, then 10,000 steps with the lean h = -0.5, a Sell
# lean, or h = 0.5, a Buy lean. The conformity J and the Hold preference μ are the same in both
# phases. Block A runs the baseline settings under two exit rules at J = 0, 2, and 4: under the exit
# rule "empty", a player leaves when it owns no share or when its cash is below the dealer's price;
# under the exit rule "turnover", the player in each seat leaves with the chance 0.001 in each step.
# Block B keeps the exit rule "empty" and moves one lever away from the baseline at J = 0 and 2. A
# lever is the Hold preference μ, the news chance ν, or the starting cash and shares of every
# player. Both blocks run on the preferential-attachment graph and on the grid, with replicates 1
# and 2. The runner reads the bins of the social players every 100 steps, so that the last tenth of
# each phase of the full pilot holds 10 rows of the bins table.
#
# The script runs the 144 cases into `studies/pilots/output/pilot1/`, writes the summary table
# `pilot1-summary.csv` and the verdict table `pilot1-verdict.csv` into `studies/pilots/results/`,
# draws the plots into `studies/pilots/output/pilot1/figs/`, and prints the verdict table. A second
# start of the same command continues an interrupted run. Run the script from the repository root,
# on at most 10 threads:
#
#   julia -t 10 --project=studies --startup-file=no studies/pilots/pilot1-social-effect.jl
#
# The argument `smoke` runs the first 8 cases at 16 x 16 traders and 100 steps per phase into a
# temporary folder, and writes no result table:
#
#   julia -t 4 --project=studies --startup-file=no studies/pilots/pilot1-social-effect.jl smoke
#
# Functions (the shared helpers `lastpart`, `windowmean`, `windowmedian`, `binsmean`, `checkthreads`,
# `issmoke`, `checksavedcase`, and `numberlabel` are in `studies/src/Pilots.jl`):
#
#   pilot1cases(; side, shrink)                       the 144 cases of the pilot
#   pilot1case(factors, change, side, steps)          one case, built from its factors
#   pilot1row(case, loaded)                           the summary row of one saved case
#   pilot1summary(folder, cases)                      the summary table, one row per case
#   pilot1index(summary)                              the summary row of each combination of factors
#   pilot1value(summary, index, key, column)          one value of the summary, or missing
#   pilot1verdict(summary)                            the verdict table, one row per combination with J > 0
#   pilot1words(value)                                the words that a plot uses for a graph, an exit rule, or a lever
#   pilot1timeplots(folder, summary, kind, h, figs)   the price plot and the nonzero plot of a graph and a lean h
#   pilot1effectplot(verdict, path)                   the plot of the effect against the nonzero share
#   pilot1plots(folder, summary)                      writes every plot and returns the paths of the files
#   main()                                            runs the pilot and prints the verdict table
# ------------------------------------------------------------------------------------------------ #

# load the study code, unless the test runner has already loaded it -
if (isdefined(Main, :baselinesettings) == false)
    include(joinpath(@__DIR__, "..", "Include.jl"))
end

# write the plots to files, with no window, on a computer with or without a display -
ENV["GKSwstype"] = "100"
using Plots

"""
    pilot1cases(; side::Int64 = 256, shrink::Int64 = 1) -> Vector

Return the 144 cases of pilot 1. Each case runs two phases of `div(10000, shrink)` steps, the first phase with the
lean h = 0 and the second phase with the lean h of the case. The lean h, the conformity J, and the Hold preference μ
are the three settings of the entry mix, the distribution from which every new player draws its policy, the rule
that gives a social player a signal, Buy, Hold, or Sell, for each bin it reads. The conformity J, the Hold
preference μ, the exit rule, the news chance ν, and the starting cash and shares of the case hold for the whole run,
so the settings of the case carry them. The lever of a case is the setting, or the pair of settings for the starting
cash and shares, that the case moves away from the baseline settings, and the label of the lever names the setting
and its value. Block A comes first, then block B:

- Block A, 48 cases: the lever `"base"`, which moves no setting, under the exit rule `"empty"` and the exit rule
  `"turnover"` with the turnover chance 0.001, at the conformity J = 0, 2, and 4.
- Block B, 96 cases: the exit rule `"empty"` and one of six levers, at the conformity J = 0 and 2. The levers are the
  Hold preference μ = -1 (`"mu-1"`) and μ = 1 (`"mu1"`), the news chance ν = 0.05 (`"nu0.05"`) and ν = 0.2
  (`"nu0.2"`), and the starting cash and shares of every player, 300 USD and 3 shares (`"budget300x3"`) or
  10,000 USD and 100 shares (`"budget10000x100"`).

Within a block, the loops run over the exit rule (block A) or the lever (block B), then the conformity J, the lean
h = -0.5 and 0.5, the graph `"preferential"` and `"grid"`, and the replicate r = 1 and 2, with the replicate innermost.

### Arguments
- `side::Int64`: the number of traders along one side of the square of traders; the default is `256`.
- `shrink::Int64`: the number that divides every number of steps; the default is `1`.

### Returns
- `Vector`: the 144 cases, each a NamedTuple that `pilot1case(...)` builds.

### Example
```julia
cases = pilot1cases(; side = 16, shrink = 100);
cases[1].name   # "A-empty-J0-h-0.5-preferential-r1"
```

### Throws
- `ArgumentError`: when `shrink` is less than 1 or greater than 10000, because a phase needs at least one step.
"""
function pilot1cases(; side::Int64 = 256, shrink::Int64 = 1)::Vector

    # check that every phase keeps at least one step -
    if (shrink < 1 || shrink > 10000)
        throw(ArgumentError("shrink must lie between 1 and 10000, but it is $(shrink)"))
    end
    steps = div(10000, shrink)
    cases = NamedTuple[]

    # block A: the baseline settings under each exit rule, at three values of the conformity J -
    for rule in ["empty", "turnover"]
        for J in [0.0, 2.0, 4.0]
            for h in [-0.5, 0.5]
                for kind in ["preferential", "grid"]
                    for r in [1, 2]
                        factors = (block = "A", lever = "base", exit = rule, J = J, h = h, kind = kind, r = r)
                        push!(cases, pilot1case(factors, NamedTuple(), side, steps))
                    end
                end
            end
        end
    end

    # the six levers of block B: the label of each lever and the settings that the lever changes -
    levers = [(label = "mu-1", change = (hold = -1.0,)), (label = "mu1", change = (hold = 1.0,)),
        (label = "nu0.05", change = (news = 0.05,)), (label = "nu0.2", change = (news = 0.2,)),
        (label = "budget300x3", change = (cash = 300.0, holdings = 3)),
        (label = "budget10000x100", change = (cash = 10000.0, holdings = 100))]

    # block B: the exit rule empty and one lever, at two values of the conformity J -
    for lever in levers
        for J in [0.0, 2.0]
            for h in [-0.5, 0.5]
                for kind in ["preferential", "grid"]
                    for r in [1, 2]
                        factors = (block = "B", lever = lever.label, exit = "empty", J = J, h = h, kind = kind, r = r)
                        push!(cases, pilot1case(factors, lever.change, side, steps))
                    end
                end
            end
        end
    end

    return cases
end

"""
    pilot1case(factors::NamedTuple, change::NamedTuple, side::Int64, steps::Int64) -> NamedTuple

Return one case of pilot 1, built from its factors. The settings of the case are the baseline settings with the side
`side`, the graph `factors.kind`, the exit rule `factors.exit`, the conformity J set to `factors.J`, the settings in
`change`, and the graph seed and the market seed set to the replicate `factors.r`. The case runs two phases of
`steps` steps, the second phase with the lean h set to `factors.h`, and takes a snapshot of every player at the end
of each phase. The name of the case joins with `-` the block, the exit rule in block A or the lever in block B, the
conformity J after `J`, the lean h after `h`, the graph, and the replicate after `r`, each number as
`numberlabel(...)` writes it.

### Arguments
- `factors::NamedTuple`: the factors of the case, with the fields `block`, `lever`, `exit`, `J`, `h`, `kind`, and `r`.
- `change::NamedTuple`: the settings that the lever of the case changes, for example `(hold = -1.0,)`, and the empty
  NamedTuple `NamedTuple()` for the lever `"base"`.
- `side::Int64`: the number of traders along one side of the square of traders.
- `steps::Int64`: the number of steps of each phase.

### Returns
- `NamedTuple`: the case, with the fields `name`, `settings`, `phases`, `snapshots`, and `factors`. The runner reads
  the first four fields, and the summary reads the field `factors`.

### Example
```julia
factors = (block = "A", lever = "base", exit = "empty", J = 2.0, h = -0.5, kind = "preferential", r = 1);
case = pilot1case(factors, NamedTuple(), 16, 100);
case.name   # "A-empty-J2-h-0.5-preferential-r1"
```

### Throws
- `InexactError`: when the conformity J or the lean h is a whole number outside the range of `Int64`, as
  `numberlabel(...)` throws.
"""
function pilot1case(factors::NamedTuple, change::NamedTuple, side::Int64, steps::Int64)::NamedTuple

    # the settings: the baseline, the side, the graph, the exit rule, the conformity J, the lever, and the seeds -
    settings = merge(baselinesettings(),
        (side = side, kind = factors.kind, exit = factors.exit, conformity = factors.J), change)
    settings = withreplicate(settings, factors.r)

    # two phases: the lean h = 0, then the lean h of the case -
    phases = [(steps = steps,), (steps = steps, lean = factors.h)]

    # the second part of the name is the exit rule in block A and the lever in block B -
    if (factors.block == "A")
        varied = factors.exit
    else
        varied = factors.lever
    end
    name = join([factors.block, varied, "J" * numberlabel(factors.J), "h" * numberlabel(factors.h), factors.kind,
        "r" * string(factors.r)], "-")

    return (name = name, settings = settings, phases = phases, snapshots = [steps, 2 * steps], factors = factors)
end

"""
    pilot1row(case::NamedTuple, loaded::NamedTuple) -> NamedTuple

Return the summary row of one saved case. The docstring of `pilot1summary(...)` describes each column of the row. The
function reads the value of step `k` from row `k` of the record, and the function `pilot1summary(...)` checks that
layout with `checksavedcase(...)` before each call of `pilot1row(...)`.

### Arguments
- `case::NamedTuple`: the case, with the fields `name` and `factors`, as `pilot1case(...)` builds it.
- `loaded::NamedTuple`: the saved run of the case, as `loadcase(...)` returns it.

### Returns
- `NamedTuple`: the summary row, with the fields `name`, the seven factors, and the measures of the case.

### Example
```julia
folder = mktempdir();
case = pilot1cases(; side = 16, shrink = 100)[1];
runcases([case], folder; binevery = 100);
row = pilot1row(case, loadcase(joinpath(folder, case.name)));
```

### Throws
- `ArgumentError`: when no row of the bins table lies in the last tenth of a phase, as `binsmean(...)` throws.
- `BoundsError`: when the record holds fewer rows than the last step of phase 2.
"""
function pilot1row(case::NamedTuple, loaded::NamedTuple)::NamedTuple

    # the record, the bins table, and the last step of each phase -
    record = loaded.record
    bins = loaded.bins
    ends = phaseends(loaded.phases)
    T1 = ends[1]
    T2 = ends[2]

    # the last tenth of each phase, and the steps of each phase -
    before = lastpart(T1, T1, 10)
    after = lastpart(T2, T2 - T1, 10)
    phase1 = 1:T1
    phase2 = (T1 + 1):T2

    # the median price over the last tenth of each phase, and the log change between the two -
    pricebefore = windowmedian(record.price, before)
    priceend = windowmedian(record.price, after)
    logchange = log(priceend / pricebefore)

    # the lowest price of phase 2 for a Sell lean, the highest for a Buy lean -
    h = case.factors.h
    extreme = missing
    if (h < 0.0)
        extreme = minimum(record.price[phase2])
    elseif (h > 0.0)
        extreme = maximum(record.price[phase2])
    end

    # the steps after T1 until the price has covered half of the distance from its value at T1 to priceend -
    halfstep = halfreturnstep(record.price, priceend, T1)

    # the mean of the Buy share plus the Sell share over the last tenth of each phase -
    activity = record.buyshare .+ record.sellshare
    activitybefore = windowmean(activity, before)
    activityend = windowmean(activity, after)

    # the mean nonzero share over the bins rows of the last tenth of each phase -
    nonzerobefore = binsmean(bins, :nonzero, before)
    nonzeroend = binsmean(bins, :nonzero, after)

    # the trait means of the social players at T1 and at T2 -
    slopebefore = record.meanslope[T1]
    holdsharebefore = record.meanholdshare[T1]
    meansignalend = record.meansignal[T2]

    # the players who left in each phase -
    leftbefore = sum(record.left[phase1])
    leftafter = sum(record.left[phase2])

    # the mean shares of players who can buy and who can sell over the last tenth of phase 1 -
    canbuybefore = windowmean(record.canbuy, before)
    cansellbefore = windowmean(record.cansell, before)

    # collect the row -
    factors = case.factors
    return (name = case.name, block = factors.block, lever = factors.lever, exit = factors.exit, J = factors.J,
        h = factors.h, kind = factors.kind, r = factors.r, pricebefore = pricebefore, priceend = priceend,
        logchange = logchange, extreme = extreme, halfstep = halfstep, activitybefore = activitybefore,
        activityend = activityend, nonzerobefore = nonzerobefore, nonzeroend = nonzeroend, slopebefore = slopebefore,
        holdsharebefore = holdsharebefore, meansignalend = meansignalend, leftbefore = leftbefore,
        leftafter = leftafter, canbuybefore = canbuybefore, cansellbefore = cansellbefore)
end

"""
    pilot1summary(folder::String, cases::Vector) -> DataFrame

Return the summary table of pilot 1, one row per case, read from the runs that `runcases(...)` saved into the folder
`folder`. Before the function reads a case, the function `checksavedcase(...)` checks that the saved settings and the
saved phases equal the settings and the phases of the case. T1 is the last step of phase 1, T2 is the last step of
phase 2, and the last tenth of a phase is the window `lastpart(...)` with 10 parts, placed from `phaseends(...)`. A
social player is a player who reads the traders it follows, as opposed to a price-sensitive player, who reads only
the dealer's price. The policy of a player is the rule that gives a social player a signal, Buy, Hold, or Sell, for
each bin it reads; the mean signal, the signal slope, and the Hold share are the traits of a policy. The columns of
the summary table are:

- `name`: the name of the case, which is also the name of its folder.
- `block`, `lever`, `exit`, `J`, `h`, `kind`, `r`: the factors of the case, from the field `factors` of the case.
- `pricebefore`, `priceend`: the median price over the last tenth of phase 1 and over the last tenth of phase 2.
- `logchange`: the log price change `log(priceend / pricebefore)`.
- `extreme`: the lowest price of phase 2 when the lean h is negative, the highest price of phase 2 when the lean h is
  positive, and `missing` when the lean h is 0.
- `halfstep`: the value of `halfreturnstep(price, priceend, T1)`, the number of steps after T1 until the price has
  covered half of the distance from its value at T1 to `priceend`, and `missing` when the price does not cover half
  of the distance by T2.
- `activitybefore`, `activityend`: the mean of the Buy share plus the Sell share over the last tenth of phase 1 and
  over the last tenth of phase 2. The Buy share and the Sell share are the shares of social players who intend to
  buy and who intend to sell in a step.
- `nonzerobefore`, `nonzeroend`: the mean nonzero share, the share of social players who read a bin other than 0,
  over the rows of the bins table in the last tenth of phase 1 and in the last tenth of phase 2.
- `slopebefore`, `holdsharebefore`: the mean over the social players of the signal slope and of the Hold share of
  their policies at T1, the record columns `meanslope` and `meanholdshare`.
- `meansignalend`: the mean over the social players of the mean signal of their policies at T2, the record column
  `meansignal`.
- `leftbefore`, `leftafter`: the number of players who left in phase 1 and in phase 2.
- `canbuybefore`, `cansellbefore`: the mean, over the last tenth of phase 1, of the share of players who have the
  cash for one share at the dealer's price, and of the share of players who own at least one share.

### Arguments
- `folder::String`: the folder that holds one folder per case.
- `cases::Vector`: the cases, each with the fields `name`, `settings`, `phases`, and `factors`, as `pilot1cases(...)`
  returns them.

### Returns
- `DataFrame`: the summary table, one row per case, in the order of `cases`.

### Example
```julia
folder = mktempdir();
cases = pilot1cases(; side = 16, shrink = 100)[1:8];
runcases(cases, folder; binevery = 100);
table = pilot1summary(folder, cases);
```

### Throws
- `ArgumentError`: when the folder of a case holds no file `done`, as `loadcase(...)` throws; when the saved settings,
  the saved phases, or the record of a case do not match the case, as `checksavedcase(...)` throws; or when no row
  of the bins table of a case lies in the last tenth of a phase, as `binsmean(...)` throws.
"""
function pilot1summary(folder::String, cases::Vector)::DataFrame

    # the summary table, with a column type for each column -
    table = DataFrame(name = String[], block = String[], lever = String[], exit = String[], J = Float64[],
        h = Float64[], kind = String[], r = Int64[], pricebefore = Float64[], priceend = Float64[],
        logchange = Float64[], extreme = Union{Missing, Float64}[], halfstep = Union{Missing, Int64}[],
        activitybefore = Float64[], activityend = Float64[], nonzerobefore = Float64[], nonzeroend = Float64[],
        slopebefore = Float64[], holdsharebefore = Float64[], meansignalend = Float64[], leftbefore = Int64[],
        leftafter = Int64[], canbuybefore = Float64[], cansellbefore = Float64[])

    # read each case, check that its saved run matches it, and add its row -
    for case in cases
        loaded = loadcase(joinpath(folder, case.name))
        checksavedcase(loaded, case)
        push!(table, pilot1row(case, loaded))
    end

    return table
end

"""
    pilot1index(summary::DataFrame) -> Dict{Tuple{String, String, String, Float64, String, Float64, Int64}, Int64}

Return the row of the summary table for each combination of factors. The key of a row is the tuple
`(block, lever, exit, h, kind, J, r)`.

### Arguments
- `summary::DataFrame`: a table with the columns `block`, `lever`, `exit`, `h`, `kind`, `J`, and `r`, for example the
  summary table of `pilot1summary(...)`, or the same table read back from `pilot1-summary.csv`.

### Returns
- `Dict{Tuple{String, String, String, Float64, String, Float64, Int64}, Int64}`: the row number of each key.

### Example
```julia
index = pilot1index(table);
index[("A", "base", "empty", -0.5, "preferential", 0.0, 1)]   # 1
```

### Throws
- `ArgumentError`: when two rows of the summary table have the same factors, or when the summary table lacks one of
  the seven columns of the key.
"""
function pilot1index(summary::DataFrame)::Dict{Tuple{String, String, String, Float64, String, Float64, Int64}, Int64}

    # the key of each row, with the types of the key, so that a table read from a file gives the same keys -
    index = Dict{Tuple{String, String, String, Float64, String, Float64, Int64}, Int64}()
    for k in 1:nrow(summary)
        key = (String(summary.block[k]), String(summary.lever[k]), String(summary.exit[k]), Float64(summary.h[k]),
            String(summary.kind[k]), Float64(summary.J[k]), Int64(summary.r[k]))

        # two rows with the same factors would make each verdict ambiguous -
        if (haskey(index, key) == true)
            throw(ArgumentError("two rows of the summary have the factors $(key)"))
        end
        index[key] = k
    end

    return index
end

"""
    pilot1value(summary::DataFrame, index::Dict, key::Tuple, column::Symbol) -> Union{Missing, Float64}

Return the value of one column of the summary table in the row of one combination of factors, or `missing` when the
summary table has no row with these factors.

### Arguments
- `summary::DataFrame`: the summary table.
- `index::Dict`: the row of each combination of factors, from `pilot1index(summary)`.
- `key::Tuple`: the factors `(block, lever, exit, h, kind, J, r)` of the row.
- `column::Symbol`: the name of the column, for example `:logchange`.

### Returns
- `Union{Missing, Float64}`: the value in the row with the factors `key`, or `missing` when no row has them.

### Example
```julia
index = pilot1index(table);
pilot1value(table, index, ("A", "base", "empty", -0.5, "preferential", 0.0, 1), :logchange)
```

### Throws
- `ArgumentError`: when the summary table has a row with the factors `key` but no column `column`.
"""
function pilot1value(summary::DataFrame, index::Dict, key::Tuple, column::Symbol)::Union{Missing, Float64}

    # an absent combination of factors has no value -
    if (haskey(index, key) == false)
        return missing
    end

    return summary[index[key], column]
end

"""
    pilot1verdict(summary::DataFrame) -> DataFrame

Return the verdict table of pilot 1: one row for each combination of block, lever, exit rule, lean h, and graph, and
each conformity J > 0 that the summary table holds for that combination, in the order in which the combinations first
appear in the summary table. The replicates are the values of the column `r` of the whole summary table. The effect
of a replicate is its `logchange` at the conformity J minus its `logchange` at the conformity J = 0. The columns of
the verdict table are:

- `block`, `lever`, `exit`, `h`, `kind`, `J`: the factors of the row.
- `effect`: the mean of the effects of the replicates.
- `effectlow`, `effecthigh`: the smallest and the largest effect of the replicates.
- `social`: `true` when the effect of every replicate is at least 0.2 in size and every effect has the same sign.
- `nonzerobefore0`, `nonzerobeforeJ`: the mean over the replicates of `nonzerobefore` at the conformity J = 0 and at
  the conformity J of the row.
- `activitybefore0`, `activitybeforeJ`: the mean over the replicates of `activitybefore` at the conformity J = 0 and
  at the conformity J of the row.

A column whose value needs a case that the summary table does not hold is `missing`, so a summary of a smoke run, in
which some cases are absent, gives a verdict table without an error.

### Arguments
- `summary::DataFrame`: a table with the columns `block`, `lever`, `exit`, `J`, `h`, `kind`, `r`, `logchange`,
  `nonzerobefore`, and `activitybefore`, for example the summary table of `pilot1summary(...)`.

### Returns
- `DataFrame`: the verdict table, with the columns `block`, `lever`, `exit`, `h`, `kind`, `J`, `effect`, `effectlow`,
  `effecthigh`, `social`, `nonzerobefore0`, `nonzerobeforeJ`, `activitybefore0`, and `activitybeforeJ`.

### Example
```julia
verdict = pilot1verdict(pilot1summary(folder, cases));
```

### Throws
- `ArgumentError`: when two rows of the summary table have the same factors, or when the summary table lacks one of
  the ten columns that the verdict reads.
"""
function pilot1verdict(summary::DataFrame)::DataFrame

    # the row of each combination of factors, and the replicates of the pilot -
    index = pilot1index(summary)
    replicates = sort(unique(summary.r))

    # the combinations of block, lever, exit rule, lean h, graph, and conformity J > 0, in the order of the summary -
    combinations = Tuple{String, String, String, Float64, String, Float64}[]
    for k in 1:nrow(summary)
        combination = (String(summary.block[k]), String(summary.lever[k]), String(summary.exit[k]),
            Float64(summary.h[k]), String(summary.kind[k]), Float64(summary.J[k]))
        if (summary.J[k] > 0.0 && (combination in combinations) == false)
            push!(combinations, combination)
        end
    end

    # the verdict table; every column that needs a case can be missing -
    verdict = DataFrame(block = String[], lever = String[], exit = String[], h = Float64[], kind = String[],
        J = Float64[], effect = Union{Missing, Float64}[], effectlow = Union{Missing, Float64}[],
        effecthigh = Union{Missing, Float64}[], social = Union{Missing, Bool}[],
        nonzerobefore0 = Union{Missing, Float64}[], nonzerobeforeJ = Union{Missing, Float64}[],
        activitybefore0 = Union{Missing, Float64}[], activitybeforeJ = Union{Missing, Float64}[])

    # one row for each combination -
    for combination in combinations

        # the factors of the combination; rule is the exit rule -
        (block, lever, rule, h, kind, J) = combination

        # the values of each replicate at J = 0 and at this J; an absent case gives missing -
        effects = Union{Missing, Float64}[]
        nonzero0 = Union{Missing, Float64}[]
        nonzeroJ = Union{Missing, Float64}[]
        activity0 = Union{Missing, Float64}[]
        activityJ = Union{Missing, Float64}[]
        for r in replicates
            key0 = (block, lever, rule, h, kind, 0.0, r)
            keyJ = (block, lever, rule, h, kind, J, r)
            push!(effects,
                pilot1value(summary, index, keyJ, :logchange) - pilot1value(summary, index, key0, :logchange))
            push!(nonzero0, pilot1value(summary, index, key0, :nonzerobefore))
            push!(nonzeroJ, pilot1value(summary, index, keyJ, :nonzerobefore))
            push!(activity0, pilot1value(summary, index, key0, :activitybefore))
            push!(activityJ, pilot1value(summary, index, keyJ, :activitybefore))
        end

        # check whether every replicate has its effect -
        complete = true
        for value in effects
            if (ismissing(value) == true)
                complete = false
            end
        end

        # the mean, the smallest, and the largest effect, and whether the effect is social -
        effect = missing
        effectlow = missing
        effecthigh = missing
        social = missing
        if (complete == true)
            effect = mean(effects)
            effectlow = minimum(effects)
            effecthigh = maximum(effects)

            # social: every effect is at least 0.2 in size, and every effect has the sign of the first effect -
            social = true
            for value in effects
                if (abs(value) < 0.2 || sign(value) != sign(effects[1]))
                    social = false
                end
            end
        end

        # the means over the replicates; mean(...) gives missing when a value is missing -
        push!(verdict, (block = block, lever = lever, exit = rule, h = h, kind = kind, J = J, effect = effect,
            effectlow = effectlow, effecthigh = effecthigh, social = social, nonzerobefore0 = mean(nonzero0),
            nonzerobeforeJ = mean(nonzeroJ), activitybefore0 = mean(activity0), activitybeforeJ = mean(activityJ)))
    end

    return verdict
end

"""
    pilot1words(value::String) -> String

Return the words that a plot uses for a graph, an exit rule, or a lever. A lever is the setting that a case of block B
moves away from the baseline settings.

### Arguments
- `value::String`: the graph `"preferential"` or `"grid"`, the exit rule `"empty"` or `"turnover"`, or the label of a
  lever, such as `"base"`, `"mu-1"`, or `"budget300x3"`.

### Returns
- `String`: the words of the value, for example `"preferential-attachment graph"`, `"players leave when empty"`, or
  `"Hold preference μ = -1"`; any other value comes back unchanged.

### Example
```julia
pilot1words("empty")         # "players leave when empty"
pilot1words("budget300x3")   # "starting cash 300 USD and 3 shares"
```
"""
function pilot1words(value::String)::String

    # the words of each graph and each exit rule -
    if (value == "preferential")
        return "preferential-attachment graph"
    elseif (value == "grid")
        return "grid graph"
    elseif (value == "empty")
        return "players leave when empty"
    elseif (value == "turnover")
        return "random turnover"
    end

    # the words of each lever, which say what the lever changes -
    if (value == "base")
        return "baseline settings, no lever"
    elseif (value == "mu-1")
        return "Hold preference μ = -1"
    elseif (value == "mu1")
        return "Hold preference μ = 1"
    elseif (value == "nu0.05")
        return "news chance ν = 0.05"
    elseif (value == "nu0.2")
        return "news chance ν = 0.2"
    elseif (value == "budget300x3")
        return "starting cash 300 USD and 3 shares"
    elseif (value == "budget10000x100")
        return "starting cash 10,000 USD and 100 shares"
    end

    # any other value keeps its name -
    return value
end

"""
    pilot1timeplots(folder::String, summary::DataFrame, kind::String, h::Float64, figs::String) -> Vector{String}

Write the price plot and the nonzero plot of one graph and one lean h, for the cases of block A with replicate 1. The
price plot draws the price against the step, and the nonzero plot draws the nonzero share, the share of social
players who read a bin other than 0, against the step. A social player is a player who reads the traders it follows.
Each plot has one panel for each exit rule, the exit rule `"empty"` beside the exit rule `"turnover"`, with one
vertical scale for both panels, and one line for each conformity J of 0, 2, and 4. A dashed vertical line marks the
last step with the lean h = 0, the end of phase 1. A plot leaves out an exit rule with no case in the summary table,
and a panel leaves out a conformity J with no case in the summary table.

### Arguments
- `folder::String`: the folder that holds one folder per case.
- `summary::DataFrame`: the summary table of `pilot1summary(...)`.
- `kind::String`: the graph, `"preferential"` or `"grid"`.
- `h::Float64`: the lean h of phase 2.
- `figs::String`: the folder of the plot files.

### Returns
- `Vector{String}`: the paths of the two files `pilot1-price-<kind>-h<h>.png` and `pilot1-nonzero-<kind>-h<h>.png`
  in the folder `figs`, or an empty vector when the summary table holds none of the cases of the two plots.

### Example
```julia
paths = pilot1timeplots(folder, table, "preferential", -0.5, mktempdir());
```

### Throws
- `ArgumentError`: when two rows of the summary table have the same factors, as `pilot1index(...)` throws, or when the
  folder of a plotted case holds no file `done`, as `loadcase(...)` throws.
"""
function pilot1timeplots(folder::String, summary::DataFrame, kind::String, h::Float64, figs::String)::Vector{String}

    # the row of each combination of factors -
    index = pilot1index(summary)

    # one price panel and one nonzero panel for each exit rule -
    pricepanels = []
    nonzeropanels = []
    for rule in ["empty", "turnover"]
        title = "$(pilot1words(kind)), lean h = $(numberlabel(h)), $(pilot1words(rule))"
        pricepanel = plot(; xlabel = "step", ylabel = "price (USD per share)", title = title, titlefontsize = 10,
            guidefontsize = 9, legend = :best)
        nonzeropanel = plot(; xlabel = "step", ylabel = "share of social players who read a bin other than 0",
            title = title, titlefontsize = 10, guidefontsize = 9, legend = :best)

        # one line for each conformity J with a case in the summary, in the same color in every panel -
        lines = 0
        laststep = 0
        conformities = [0.0, 2.0, 4.0]
        for c in eachindex(conformities)
            J = conformities[c]
            key = ("A", "base", rule, h, kind, J, 1)
            if (haskey(index, key) == true)
                loaded = loadcase(joinpath(folder, summary.name[index[key]]))
                laststep = phaseends(loaded.phases)[1]
                label = "conformity J = $(numberlabel(J))"
                plot!(pricepanel, loaded.record.step, loaded.record.price; label = label, color = c)
                plot!(nonzeropanel, loaded.bins.step, loaded.bins.nonzero; label = label, color = c,
                    marker = :circle, markersize = 2)
                lines += 1
            end
        end

        # keep the panels of an exit rule with at least one line, and mark the last step with the lean h = 0 -
        if (lines > 0)
            vline!(pricepanel, [laststep]; label = "last step with the lean h = 0", color = :gray, linestyle = :dash)
            vline!(nonzeropanel, [laststep]; label = "last step with the lean h = 0", color = :gray, linestyle = :dash)
            push!(pricepanels, pricepanel)
            push!(nonzeropanels, nonzeropanel)
        end
    end

    # no panel: the summary table holds none of the cases of the two plots -
    paths = String[]
    if (isempty(pricepanels) == true)
        return paths
    end

    # put the panels side by side on one vertical scale, and write the two files -
    panelcount = length(pricepanels)
    pricepath = joinpath(figs, "pilot1-price-$(kind)-h$(numberlabel(h)).png")
    nonzeropath = joinpath(figs, "pilot1-nonzero-$(kind)-h$(numberlabel(h)).png")
    savefig(plot(pricepanels...; layout = (1, panelcount), link = :y, size = (650 * panelcount, 450),
        margin = 5Plots.mm), pricepath)
    savefig(plot(nonzeropanels...; layout = (1, panelcount), link = :y, size = (650 * panelcount, 450),
        margin = 5Plots.mm), nonzeropath)
    push!(paths, pricepath)
    push!(paths, nonzeropath)

    return paths
end

"""
    pilot1effectplot(verdict::DataFrame, path::String) -> Bool

Write the plot of the effect of the conformity J against the nonzero share before the lean h, for every row of the
verdict table with an effect. The effect is the change in log(price at the end / price before the lean) when the
conformity J goes from 0 to the conformity J of the row, and the nonzero share is the share of social players who read
a bin other than 0. The plot has one column of panels for each graph with at least one effect. The top row of panels
uses `nonzerobefore0`, the nonzero share at the conformity J = 0, and the bottom row uses `nonzerobeforeJ`, the
nonzero share at the conformity J of the row. Each point is one row of the verdict table at its mean effect, with a
bar from `effectlow` to `effecthigh`. The color of a point names its exit rule and its conformity J, the shape of a
point names its lever, and a filled point has a Buy lean h > 0 while an open point has a Sell lean h < 0. Two dashed
lines mark the effects -0.2 and 0.2, the sizes that the column `social` needs.

### Arguments
- `verdict::DataFrame`: the verdict table of `pilot1verdict(...)`.
- `path::String`: the path of the PNG file.

### Returns
- `Bool`: `true` when the function wrote the file, and `false` when no row of the verdict table has an effect, as in
  a smoke run.

### Example
```julia
pilot1effectplot(pilot1verdict(table), joinpath(mktempdir(), "pilot1-effect-nonzero.png"))
```

### Throws
- `ArgumentError`: when the verdict table lacks one of the columns that `pilot1verdict(...)` writes.
"""
function pilot1effectplot(verdict::DataFrame, path::String)::Bool

    # the graphs with at least one row that has an effect -
    kinds = String[]
    for kind in ["preferential", "grid"]
        for k in 1:nrow(verdict)
            if (verdict.kind[k] == kind && ismissing(verdict.effect[k]) == false && (kind in kinds) == false)
                push!(kinds, kind)
            end
        end
    end

    # no row with an effect: the plot has nothing to draw -
    if (isempty(kinds) == true)
        return false
    end

    # one color for each pair of exit rule and conformity J, and one shape for each lever, in the order of the table -
    pairs = Tuple{String, Float64}[]
    colorof = Dict{Tuple{String, Float64}, Int64}()
    levers = String[]
    shapeof = Dict{String, Int64}()
    for k in 1:nrow(verdict)
        pair = (String(verdict.exit[k]), Float64(verdict.J[k]))
        if (haskey(colorof, pair) == false)
            push!(pairs, pair)
            colorof[pair] = length(pairs)
        end
        lever = String(verdict.lever[k])
        if (haskey(shapeof, lever) == false)
            push!(levers, lever)
            shapeof[lever] = length(levers)
        end
    end
    swatches = palette(:default)
    shapes = [:circle, :rect, :diamond, :utriangle, :dtriangle, :pentagon, :hexagon, :star5]

    # one panel for each nonzero share and each graph with an effect -
    panels = []
    for column in [:nonzerobefore0, :nonzerobeforeJ]
        for kind in kinds

            # the axis labels; the label of the nonzero share names the conformity J of this row of panels -
            xlabel = "share of social players who read a bin other than 0 before the lean,\n"
            if (column == :nonzerobefore0)
                xlabel = xlabel * "at the conformity J = 0"
            else
                xlabel = xlabel * "at the conformity J of the point"
            end
            ylabel = "change in log(price at the end / price before the lean)\nwhen the conformity J goes from 0 to J"
            title = "$(pilot1words(kind)), every row of the verdict table"
            panel = plot(; xlabel = xlabel, ylabel = ylabel, title = title, titlefontsize = 10, guidefontsize = 8,
                legend = :outerright, legendfontsize = 7)

            # one point for each row of this graph with an effect and a nonzero share -
            for k in 1:nrow(verdict)
                if (verdict.kind[k] == kind && ismissing(verdict.effect[k]) == false &&
                    ismissing(verdict[k, column]) == false)

                    # the color of the exit rule and the conformity J, and the shape of the lever -
                    swatch = swatches[mod1(colorof[(String(verdict.exit[k]), Float64(verdict.J[k]))], length(swatches))]
                    shape = shapes[mod1(shapeof[String(verdict.lever[k])], length(shapes))]

                    # a filled point for a Buy lean, and an open point for a Sell lean -
                    face = swatch
                    if (verdict.h[k] < 0.0)
                        face = :white
                    end
                    below = verdict.effect[k] - verdict.effectlow[k]
                    above = verdict.effecthigh[k] - verdict.effect[k]
                    scatter!(panel, [verdict[k, column]], [verdict.effect[k]]; yerror = ([below], [above]),
                        markershape = shape, markercolor = face, markerstrokecolor = swatch, markerstrokewidth = 1.5,
                        markersize = 6, label = "")
                end
            end

            # the legend: an entry for each lever, each exit rule and conformity J, and each sign of the lean h -
            for lever in levers
                scatter!(panel, [NaN], [NaN]; markershape = shapes[mod1(shapeof[lever], length(shapes))],
                    markercolor = :gray, markerstrokecolor = :gray, markersize = 6, label = pilot1words(lever))
            end
            for pair in pairs
                plot!(panel, [NaN], [NaN]; linecolor = swatches[mod1(colorof[pair], length(swatches))], linewidth = 6,
                    label = "$(pilot1words(pair[1])), conformity J = $(numberlabel(pair[2]))")
            end
            scatter!(panel, [NaN], [NaN]; markershape = :circle, markercolor = :black, markerstrokecolor = :black,
                markersize = 6, label = "filled point: Buy lean h > 0")
            scatter!(panel, [NaN], [NaN]; markershape = :circle, markercolor = :white, markerstrokecolor = :black,
                markersize = 6, label = "open point: Sell lean h < 0")

            # mark the sizes of effect that the column social needs -
            hline!(panel, [-0.2, 0.2]; label = "effect -0.2 and 0.2, the sizes that social needs", color = :gray,
                linestyle = :dash)
            push!(panels, panel)
        end
    end

    # write the panels, one column for each graph with an effect -
    savefig(plot(panels...; layout = (2, length(kinds)), size = (1100 * length(kinds), 1100), margin = 5Plots.mm,
        left_margin = 15Plots.mm), path)
    return true
end

"""
    pilot1plots(folder::String, summary::DataFrame) -> Vector{String}

Write every plot of pilot 1 into the folder `joinpath(folder, "figs")`: for each graph and each lean h, the price plot
and the nonzero plot of `pilot1timeplots(...)`, and the plot of the effect against the nonzero share of
`pilot1effectplot(...)`, from the verdict table of `pilot1verdict(summary)`. A plot whose cases are all absent from
the summary table is not written.

### Arguments
- `folder::String`: the folder that holds one folder per case.
- `summary::DataFrame`: the summary table of `pilot1summary(...)`.

### Returns
- `Vector{String}`: the paths of the files that the function wrote.

### Example
```julia
paths = pilot1plots(folder, pilot1summary(folder, cases));
```

### Throws
- `ArgumentError`: when two rows of the summary table have the same factors, when the folder of a plotted case holds
  no file `done`, or when the summary table lacks a column that the verdict reads, as `pilot1timeplots(...)` and
  `pilot1verdict(...)` throw.
"""
function pilot1plots(folder::String, summary::DataFrame)::Vector{String}

    # the folder of the plot files -
    figs = joinpath(folder, "figs")
    mkpath(figs)

    # the price plot and the nonzero plot of each graph and each lean h -
    paths = String[]
    for kind in ["preferential", "grid"]
        for h in [-0.5, 0.5]
            append!(paths, pilot1timeplots(folder, summary, kind, h, figs))
        end
    end

    # the plot of the effect of the conformity J against the nonzero share -
    path = joinpath(figs, "pilot1-effect-nonzero.png")
    if (pilot1effectplot(pilot1verdict(summary), path) == true)
        push!(paths, path)
    end

    return paths
end

"""
    main() -> Nothing

Run pilot 1 and print its verdict table. With the command-line argument `smoke`, the function runs the first 8 cases
of `pilot1cases(; side = 16, shrink = 100)` into a temporary folder and writes no result table. With no argument,
the function runs every case of `pilot1cases()` that is not done into `studies/pilots/output/pilot1/`, and writes
`pilot1-summary.csv` and `pilot1-verdict.csv` into `studies/pilots/results/`. In both runs, the runner reads the bins
of the social players every 100 steps, and the function then draws the plots of `pilot1plots(...)`, prints the
verdict table in full, and prints the line `pilot 1 finished`.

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
  `pilot1summary(...)`, or `pilot1plots(...)` throws.
"""
function main()

    # check the number of threads, because a pilot runs on at most 10 threads -
    checkthreads()

    # the cases and the folder of the runs: a smoke run with the argument smoke, the full pilot with no argument -
    smoke = issmoke(ARGS)
    if (smoke == true)
        cases = pilot1cases(; side = 16, shrink = 100)[1:8]
        folder = mktempdir()
    else
        cases = pilot1cases()
        folder = joinpath(@__DIR__, "output", "pilot1")
    end

    # run every case that is not done, with a row of the bins table every 100 steps -
    runcases(cases, folder; binevery = 100)

    # the summary table and the verdict table -
    table = pilot1summary(folder, cases)
    verdict = pilot1verdict(table)

    # write the two result tables, except in a smoke run -
    if (smoke == false)
        results = joinpath(@__DIR__, "results")
        mkpath(results)
        CSV.write(joinpath(results, "pilot1-summary.csv"), table)
        CSV.write(joinpath(results, "pilot1-verdict.csv"), verdict)
    end

    # draw the plots -
    pilot1plots(folder, table)

    # print the verdict table in full -
    show(stdout, verdict; allrows = true, allcols = true)
    println()
    println("pilot 1 finished")

    return nothing
end

if (abspath(PROGRAM_FILE) == @__FILE__)
    main()
end
