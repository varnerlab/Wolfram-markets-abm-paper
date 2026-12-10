# ------------------------------------------------------------------------------------------------ #
# pilot1-social-effect.jl
#
# Runs pilot 1, the social effect when traders leave when empty. The social effect of the conformity
# J is the change that J makes to the crash or the bubble that a lean h of the entry mix causes. A
# throwaway check found that the conformity J changes a crash or a bubble under random turnover and
# changes nothing when traders leave when empty. The pilot checks whether the finding of the
# throwaway check holds at 256 x 256 traders, and whether the reason is that too few traders show
# Buy or Sell for a social player to read a bin other than 0. The bin of a social player is the sum,
# rescaled to the range -4 to 4 and rounded, of the intentions (Buy 1, Hold 0, Sell -1) that the
# traders whom the player follows showed in the step before.
#
# Each case runs 10,000 steps with the lean h = 0, then 10,000 steps with the lean h = -0.5, a Sell
# lean, or h = 0.5, a Buy lean. The conformity J and the Hold preference μ of the entry mix are the
# same in both phases. Block A runs the baseline settings under two exit rules at J = 0, 2, and 4:
# under the exit rule "empty", a player leaves when it owns no share or when its cash is below the
# dealer's price; under the exit rule "turnover", the player in each seat leaves with the chance
# 0.001 in each step. Block B keeps the exit rule "empty" and moves one lever away from the baseline
# at J = 0 and 2. A lever is the Hold preference μ, the news chance ν, or the starting cash and
# shares of every player. Both blocks run on the preferential-attachment graph and on the grid, with
# replicates 1 and 2.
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
# Functions:
#
#   pilot1cases(; side, shrink)                       the 144 cases of the pilot
#   pilot1case(factors, change, side, steps)          one case, built from its factors
#   pilot1label(x)                                    the text of a number in a case name or a file name
#   pilot1window(ends, k)                             the steps of the last tenth of phase k
#   pilot1nonzero(bins, window)                       the mean nonzero share over the bins rows of a window
#   pilot1row(case, loaded)                           the summary row of one saved case
#   pilot1summary(folder, cases)                      the summary table, one row per case
#   pilot1index(summary)                              the summary row of each combination of factors
#   pilot1value(summary, index, key, column)          one value of the summary, or missing
#   pilot1verdict(summary)                            the verdict table, one row per combination with J > 0
#   pilot1words(value)                                the words that a plot uses for a graph or an exit rule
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
lean h = 0 and the second phase with the lean h of the case. The conformity J, the Hold preference μ, the exit
rule, the news chance ν, and the starting cash and shares of the case hold for the whole run, so the settings of the
case carry them. The lever of a case is the setting, or the pair of settings for the starting cash and shares, that
the case moves away from the baseline settings, and the label of the lever names the setting and its value. Block A
comes first, then block B:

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
conformity J after `J`, the lean h after `h`, the graph, and the replicate after `r`.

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
    name = join([factors.block, varied, "J" * pilot1label(factors.J), "h" * pilot1label(factors.h), factors.kind,
        "r" * string(factors.r)], "-")

    return (name = name, settings = settings, phases = phases, snapshots = [steps, 2 * steps], factors = factors)
end

"""
    pilot1label(x::Float64) -> String

Return the text of a number in a case name or a file name: a whole number without its decimal point, and any other
number as `string(x)` writes it.

### Arguments
- `x::Float64`: the number, for example the conformity J or the lean h.

### Returns
- `String`: the text of the number, for example `"2"` for `2.0` and `"-0.5"` for `-0.5`.

### Example
```julia
pilot1label(2.0)    # "2"
pilot1label(-0.5)   # "-0.5"
```
"""
function pilot1label(x::Float64)::String

    # a whole number loses its decimal point -
    if (isinteger(x) == true)
        return string(Int64(x))
    end
    return string(x)
end

"""
    pilot1window(ends::Vector{Int64}, k::Int64) -> UnitRange{Int64}

Return the steps of the last tenth of phase `k`. The last tenth of a phase that ends at step T and has n steps is the
steps `T - div(n, 10) + 1` to `T`, and the last tenth holds at least the step T.

### Arguments
- `ends::Vector{Int64}`: the last step of each phase, as `phaseends(...)` returns them.
- `k::Int64`: the number of the phase.

### Returns
- `UnitRange{Int64}`: the steps of the last tenth of phase `k`.

### Example
```julia
pilot1window([10000, 20000], 2)   # 19001:20000
```
"""
function pilot1window(ends::Vector{Int64}, k::Int64)::UnitRange{Int64}

    # the first step of phase k -
    start = 1
    if (k > 1)
        start = ends[k - 1] + 1
    end

    # a tenth of the steps of the phase, and at least one step -
    width = max(div(ends[k] - start + 1, 10), 1)

    return (ends[k] - width + 1):ends[k]
end

"""
    pilot1nonzero(bins::DataFrame, window::UnitRange{Int64}) -> Float64

Return the mean nonzero share over the rows of the bins table whose step lies in a window. The nonzero share, the
column `nonzero` of the bins table, is the share of social players who read a bin other than 0. The runner writes a
row of the bins table at the last step of each phase, so the last tenth of a phase holds at least one row.

### Arguments
- `bins::DataFrame`: the bins table of a case, as `loadcase(...)` returns it.
- `window::UnitRange{Int64}`: the steps of the window.

### Returns
- `Float64`: the mean of the column `nonzero` over the rows whose step lies in `window`.

### Example
```julia
loaded = loadcase(joinpath("studies", "pilots", "output", "pilot1", "A-empty-J0-h-0.5-preferential-r1"));
pilot1nonzero(loaded.bins, 9001:10000)
```

### Throws
- `ArgumentError`: when no row of the bins table lies in `window`.
"""
function pilot1nonzero(bins::DataFrame, window::UnitRange{Int64})::Float64

    # add up the nonzero share of each row whose step lies in the window -
    total = 0.0
    rows = 0
    for k in 1:nrow(bins)
        if (bins.step[k] >= first(window) && bins.step[k] <= last(window))
            total += bins.nonzero[k]
            rows += 1
        end
    end

    # a window with no row has no mean; the runner always writes the row of the last step of a phase -
    if (rows == 0)
        throw(ArgumentError("the bins table has no row in the steps $(window), not even at step $(last(window))"))
    end

    return total / rows
end

"""
    pilot1row(case::NamedTuple, loaded::NamedTuple) -> NamedTuple

Return the summary row of one saved case. The docstring of `pilot1summary(...)` describes each column of the row.

### Arguments
- `case::NamedTuple`: the case, with the fields `name` and `factors`, as `pilot1case(...)` builds it.
- `loaded::NamedTuple`: the saved run of the case, as `loadcase(...)` returns it.

### Returns
- `NamedTuple`: the summary row, with the fields `name`, the seven factors, and the measures of the case.

### Example
```julia
folder = mktempdir();
case = pilot1cases(; side = 16, shrink = 100)[1];
runcases([case], folder);
row = pilot1row(case, loadcase(joinpath(folder, case.name)));
```

### Throws
- `ArgumentError`: when the record does not hold one row per step from step 1 to the last step of phase 2, or when
  no row of the bins table lies in the last tenth of a phase.
"""
function pilot1row(case::NamedTuple, loaded::NamedTuple)::NamedTuple

    # the record, the bins table, and the last step of each phase -
    record = loaded.record
    bins = loaded.bins
    ends = phaseends(loaded.phases)
    T1 = ends[1]
    T2 = ends[2]

    # row k of the record must be step k, because the measures index the record by step -
    if (record.step != collect(1:T2))
        throw(ArgumentError("the record of the case $(case.name) does not hold one row per step from step 1 " *
            "to step $(T2)"))
    end

    # the last tenth of each phase, and the steps of phase 2 -
    before = pilot1window(ends, 1)
    after = pilot1window(ends, 2)
    phase2 = (T1 + 1):T2

    # the median price over the last tenth of each phase, and the log change between the two -
    pricebefore = median(record.price[before])
    priceend = median(record.price[after])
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
    activitybefore = mean(record.buyshare[before] .+ record.sellshare[before])
    activityend = mean(record.buyshare[after] .+ record.sellshare[after])

    # the mean nonzero share over the bins rows of the last tenth of each phase -
    nonzerobefore = pilot1nonzero(bins, before)
    nonzeroend = pilot1nonzero(bins, after)

    # the trait means of the social players at T1 and at T2 -
    slopebefore = record.meanslope[T1]
    holdsharebefore = record.meanholdshare[T1]
    meansignalend = record.meansignal[T2]

    # the players who left in each phase -
    leftbefore = sum(record.left[1:T1])
    leftafter = sum(record.left[phase2])

    # the shares of players who can buy and who can sell at T1 -
    canbuybefore = record.canbuy[T1]
    cansellbefore = record.cansell[T1]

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
`folder`. T1 is the last step of phase 1, T2 is the last step of phase 2, and the last tenth of a phase is the window
that `pilot1window(...)` places from `phaseends(...)`. The columns of the summary table are:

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
- `canbuybefore`, `cansellbefore`: the share of players who have the cash for one share at the dealer's price, and
  the share of players who own at least one share, at T1.

### Arguments
- `folder::String`: the folder that holds one folder per case.
- `cases::Vector`: the cases, each with the fields `name` and `factors`, as `pilot1cases(...)` returns them.

### Returns
- `DataFrame`: the summary table, one row per case, in the order of `cases`.

### Example
```julia
folder = mktempdir();
cases = pilot1cases(; side = 16, shrink = 100)[1:8];
runcases(cases, folder);
table = pilot1summary(folder, cases);
```

### Throws
- `ArgumentError`: when the folder of a case holds no file `done`, as `loadcase(...)` throws; when the record of a
  case does not hold one row per step; or when no row of the bins table of a case lies in the last tenth of a phase.
"""
function pilot1summary(folder::String, cases::Vector)::DataFrame

    # the summary table, with a column type for each column -
    table = DataFrame(name = String[], block = String[], lever = String[], exit = String[], J = Float64[],
        h = Float64[], kind = String[], r = Int64[], pricebefore = Float64[], priceend = Float64[],
        logchange = Float64[],
        extreme = Union{Missing, Float64}[], halfstep = Union{Missing, Int64}[], activitybefore = Float64[],
        activityend = Float64[], nonzerobefore = Float64[], nonzeroend = Float64[], slopebefore = Float64[],
        holdsharebefore = Float64[], meansignalend = Float64[], leftbefore = Int64[], leftafter = Int64[],
        canbuybefore = Float64[], cansellbefore = Float64[])

    # read each case and add its row -
    for case in cases
        loaded = loadcase(joinpath(folder, case.name))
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
- `ArgumentError`: when two rows of the summary table have the same factors.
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
- `ArgumentError`: when two rows of the summary table have the same factors.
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

Return the words that a plot uses for a graph or an exit rule.

### Arguments
- `value::String`: the graph `"preferential"` or `"grid"`, or the exit rule `"empty"` or `"turnover"`.

### Returns
- `String`: the words `"preferential-attachment graph"`, `"grid graph"`, `"players leave when empty"`, or
  `"random turnover"`; any other value comes back unchanged.

### Example
```julia
pilot1words("empty")   # "players leave when empty"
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

    # any other value keeps its name -
    return value
end

"""
    pilot1timeplots(folder::String, summary::DataFrame, kind::String, h::Float64, figs::String) -> Vector{String}

Write the price plot and the nonzero plot of one graph and one lean h, for the cases of block A with replicate 1. The
price plot draws the price against the step, and the nonzero plot draws the nonzero share, the share of social
players who read a bin other than 0, against the step. Each plot has one panel for each exit rule, the exit rule
`"empty"` beside the exit rule `"turnover"`, with one vertical scale for both panels, and one line for each
conformity J of 0, 2, and 4. A dashed vertical line marks the last step before the lean h starts. A plot leaves out
an exit rule with no case in the summary table, and a panel leaves out a conformity J with no case in the summary
table.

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
"""
function pilot1timeplots(folder::String, summary::DataFrame, kind::String, h::Float64, figs::String)::Vector{String}

    # the row of each combination of factors -
    index = pilot1index(summary)

    # one price panel and one nonzero panel for each exit rule -
    pricepanels = []
    nonzeropanels = []
    for rule in ["empty", "turnover"]
        title = "$(pilot1words(kind)), lean h = $(pilot1label(h)), $(pilot1words(rule))"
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
                plot!(pricepanel, loaded.record.step, loaded.record.price; label = "J = $(pilot1label(J))", color = c)
                plot!(nonzeropanel, loaded.bins.step, loaded.bins.nonzero; label = "J = $(pilot1label(J))", color = c,
                    marker = :circle, markersize = 3)
                lines += 1
            end
        end

        # keep the panels of an exit rule with at least one line, and mark the last step before the lean h -
        if (lines > 0)
            vline!(pricepanel, [laststep]; label = "end of the lean h = 0", color = :gray, linestyle = :dash)
            vline!(nonzeropanel, [laststep]; label = "end of the lean h = 0", color = :gray, linestyle = :dash)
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
    pricepath = joinpath(figs, "pilot1-price-$(kind)-h$(pilot1label(h)).png")
    nonzeropath = joinpath(figs, "pilot1-nonzero-$(kind)-h$(pilot1label(h)).png")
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
verdict table with an effect. The nonzero share is the share of social players who read a bin other than 0. The plot
has one column of panels for each graph with at least one effect. The top row of panels uses `nonzerobefore0`, the
nonzero share at J = 0, and the bottom row uses `nonzerobeforeJ`, the nonzero share at the conformity J of the row.
Each point is one row of the verdict table at its mean effect, with a bar from `effectlow` to `effecthigh`; the color
of a point names its exit rule, and its marker names its conformity J. Two dashed lines mark the effects -0.2 and
0.2, the sizes that the column `social` needs.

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

    # the conformities J of the verdict table, each with its own marker -
    conformities = sort(unique(verdict.J))
    markers = [:circle, :diamond, :utriangle, :square, :star5]

    # one panel for each nonzero share and each graph with an effect -
    panels = []
    for column in [:nonzerobefore0, :nonzerobeforeJ]
        for kind in kinds

            # the axis label of the nonzero share of this row of panels -
            if (column == :nonzerobefore0)
                xlabel = "share of social players who read a bin other than 0, at J = 0, before the lean h"
            else
                xlabel = "share of social players who read a bin other than 0, at this J, before the lean h"
            end
            panel = plot(; xlabel = xlabel, ylabel = "effect of J on log(price end / price before)",
                title = "$(pilot1words(kind)), every lean h and exit rule", titlefontsize = 10, guidefontsize = 8,
                legend = :best)

            # one group of points for each exit rule and each conformity J -
            for rule in ["empty", "turnover"]
                for m in eachindex(conformities)
                    J = conformities[m]

                    # the rows of this group with an effect and a nonzero share -
                    x = Float64[]
                    y = Float64[]
                    below = Float64[]
                    above = Float64[]
                    for k in 1:nrow(verdict)
                        if (verdict.kind[k] == kind && verdict.exit[k] == rule && verdict.J[k] == J &&
                            ismissing(verdict.effect[k]) == false && ismissing(verdict[k, column]) == false)
                            push!(x, verdict[k, column])
                            push!(y, verdict.effect[k])
                            push!(below, verdict.effect[k] - verdict.effectlow[k])
                            push!(above, verdict.effecthigh[k] - verdict.effect[k])
                        end
                    end

                    # draw the group, in the color of its exit rule and with the marker of its conformity J -
                    if (isempty(x) == false)
                        color = 1
                        if (rule == "turnover")
                            color = 2
                        end
                        scatter!(panel, x, y; yerror = (below, above), color = color,
                            marker = markers[mod1(m, length(markers))], markersize = 5,
                            label = "$(pilot1words(rule)), J = $(pilot1label(J))")
                    end
                end
            end

            # mark the sizes of effect that the column social needs -
            hline!(panel, [-0.2, 0.2]; label = "effect -0.2 and 0.2", color = :gray, linestyle = :dash)
            push!(panels, panel)
        end
    end

    # write the panels, one column for each graph with an effect -
    savefig(plot(panels...; layout = (2, length(kinds)), size = (650 * length(kinds), 1000), margin = 5Plots.mm), path)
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
`pilot1-summary.csv` and `pilot1-verdict.csv` into `studies/pilots/results/`. In both runs, the function then draws
the plots of `pilot1plots(...)`, prints the verdict table in full, and prints the line `pilot 1 finished`.

### Arguments
- None.

### Returns
- `Nothing`: the function writes the runs, the result tables, and the plots, and prints the verdict table.

### Example
```julia
main()
```

### Throws
- `ArgumentError`: when Julia runs on more than 10 threads, or when the command line holds an argument other than
  `smoke`.
"""
function main()

    # check the number of threads, because a pilot runs on at most 10 threads -
    if (Threads.nthreads() > 10)
        throw(ArgumentError("pilot 1 runs on at most 10 threads, but Julia runs on $(Threads.nthreads()) threads; " *
            "start Julia with -t 10 or fewer"))
    end

    # a smoke run with the argument smoke, and the full pilot with no argument -
    if (ARGS == ["smoke"])
        smoke = true
    elseif (isempty(ARGS) == true)
        smoke = false
    else
        throw(ArgumentError("the only argument of pilot 1 is smoke, but the command line holds $(ARGS)"))
    end

    # the cases and the folder of the runs -
    if (smoke == true)
        cases = pilot1cases(; side = 16, shrink = 100)[1:8]
        folder = mktempdir()
    else
        cases = pilot1cases()
        folder = joinpath(@__DIR__, "output", "pilot1")
    end

    # run every case that is not done -
    runcases(cases, folder)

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
