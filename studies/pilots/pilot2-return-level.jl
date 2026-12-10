# ------------------------------------------------------------------------------------------------ #
# pilot2-return-level.jl
#
# Runs pilot 2, the level that the price returns to after a temporary lean.
#
# The market has one seat for each trader of a social graph. A seat keeps its place in the graph,
# and the player in a seat trades from it; a new player takes the seat of each player who leaves. A
# social player reads the intentions (Buy 1, Hold 0, Sell -1) that the traders its seat follows
# showed in the step before, and the bin of a social player is the sum of those intentions, rescaled
# to the range -4 to 4 and rounded. A price-sensitive player reads only the dealer's price, and a new
# player is price-sensitive with the chance q and social otherwise. The policy of a player is the
# rule that gives a social player a signal, Buy, Hold, or Sell, for each bin it reads, and each new
# player draws its policy from the entry mix, a distribution of policies. The lean h of the entry mix
# favors Buy signals when h > 0 and Sell signals when h < 0. Under the exit rule "empty", a player
# leaves when it owns no share or when its cash is below the dealer's price.
#
# The budget of a player is the cash and the shares that the player brings into the market, and the
# cash per share of a new player is the starting cash of a new player divided by its starting
# shares. The starting players are the players in the seats when the market starts. With the
# baseline budget, a new player brings 1,000 USD and 10 shares, 100 USD per share. An earlier check
# on a market of 225 traders found that the price returned to between 84 and 107 USD per share
# after a temporary lean. The pilot changes the budget of the starting players and the budget of new
# players, and checks whether the level that the price returns to moves with the cash per share of
# a new player.
#
# Each case runs three phases: 5,000 steps with the lean h = 0, then 2,000 steps with the lean h of
# the case, h = -0.5 (a Sell lean), 0, or 0.5 (a Buy lean), then 18,000 steps with the lean h = 0.
# Every case uses the exit rule "empty", the conformity J = 0, and a dealer that starts at the price
# of 100 USD per share. The six budgets are:
#
#   base       every player starts with 1,000 USD and 10 shares, 100 USD per share
#   c2000      every player starts with 2,000 USD and 10 shares, 200 USD per share
#   c500       every player starts with 500 USD and 10 shares, 50 USD per share
#   c2000s20   every player starts with 2,000 USD and 20 shares, 100 USD per share
#   new2000    the starting players hold 1,000 USD and 10 shares, and the players who enter from the
#              start of phase 2 on bring 2,000 USD and 10 shares, 200 USD per share
#   new500     the starting players hold 1,000 USD and 10 shares, and the players who enter from the
#              start of phase 2 on bring 500 USD and 10 shares, 50 USD per share
#
# Each budget runs at each lean h with the chance q = 20/225 and q = 0, on the preferential-attachment
# graph and on the grid, with replicates 1 and 2. The runner reads the bins of the social players
# every 100 steps.
#
# The script runs the 144 cases into `studies/pilots/output/pilot2/`, writes the summary table
# `pilot2-summary.csv` and the verdict table `pilot2-verdict.csv` into `studies/pilots/results/`,
# draws the plots into `studies/pilots/output/pilot2/figs/`, and prints the verdict table. A second
# start of the same command continues an interrupted run. Run the script from the repository root,
# on at most 10 threads:
#
#   julia -t 10 --project=studies --startup-file=no studies/pilots/pilot2-return-level.jl
#
# The argument `smoke` runs the first 8 cases at 16 x 16 traders, with phases of 50, 20, and 180
# steps, into a temporary folder, and writes no result table:
#
#   julia -t 4 --project=studies --startup-file=no studies/pilots/pilot2-return-level.jl smoke
#
# Functions (the shared helpers `lastpart`, `windowmedian`, `checkthreads`, `issmoke`,
# `checksavedcase`, `numberlabel`, `factorindex`, and `factorvalue` are in `studies/src/Pilots.jl`):
#
#   pilot2budgets()                               the six budgets of the pilot
#   pilot2qcount(q)                               the price-sensitive players per 225 new players
#   pilot2qwords(q)                               the words that a plot uses for the chance q
#   pilot2leanwords(h)                            the words that a plot uses for the lean h
#   pilot2graphwords(kind)                        the words that a plot uses for a graph
#   pilot2cases(; side, shrink)                   the 144 cases of the pilot
#   pilot2case(factors, budget, side, steps)      one case, built from its factors
#   pilot2extreme(price, reference, window)       the price farthest from a reference, and its step
#   pilot2row(case, loaded)                       the summary row of one saved case
#   pilot2summary(folder, cases)                  the summary table, one row per case
#   pilot2verdict(summary)                        the verdict table, one row per budget, chance q, and graph
#   pilot2priceplot(folder, summary, kind, q, figs)   the price plot of each budget, for one graph and chance q
#   pilot2levelplot(summary, path)                the plot of the level at the end against the target
#   pilot2plots(folder, summary)                  writes every plot and returns the paths of the files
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
    pilot2budgets() -> Vector{NamedTuple}

Return the six budgets of pilot 2. The budget of a player is the cash and the shares that the player brings into the
market. The starting players are the players in the seats when the market starts, and the new players are the players
who take the seats of players who leave. The cash per share of a new player is the starting cash of a new player
divided by its starting shares, and the summary calls the cash per share of a new player in phases 2 and 3 the target
of the budget. The budgets are, in order:

- `"base"`: every player starts with 1,000 USD and 10 shares; the target is 100 USD per share.
- `"c2000"`: every player starts with 2,000 USD and 10 shares; the target is 200 USD per share.
- `"c500"`: every player starts with 500 USD and 10 shares; the target is 50 USD per share.
- `"c2000s20"`: every player starts with 2,000 USD and 20 shares; the target is 100 USD per share.
- `"new2000"`: the starting players hold 1,000 USD and 10 shares, and the players who enter from the start of phase 2
  on bring 2,000 USD and 10 shares; the target is 200 USD per share.
- `"new500"`: the starting players hold 1,000 USD and 10 shares, and the players who enter from the start of phase 2
  on bring 500 USD and 10 shares; the target is 50 USD per share.

### Arguments
- None.

### Returns
- `Vector{NamedTuple}`: the six budgets, each with the fields `label`, the name of the budget in the case names;
  `cash` and `holdings`, the cash and the shares of the starting players, which the settings of a case carry;
  `change`, the budget that phase 2 names for new players, or the empty NamedTuple `NamedTuple()` when new players
  bring the budget of the starting players; `target`, the cash per share of a new player in phases 2 and 3; and
  `words`, the words that a plot legend uses for the budget.

### Example
```julia
budgets = pilot2budgets();
budgets[5].change   # (cash = 2000.0, holdings = 10)
```
"""
function pilot2budgets()::Vector{NamedTuple}

    # the budgets in which every player starts with the same cash and shares -
    budgets = NamedTuple[]
    push!(budgets, (label = "base", cash = 1000.0, holdings = 10, change = NamedTuple(), target = 100.0,
        words = "all players start with 1,000 USD and 10 shares"))
    push!(budgets, (label = "c2000", cash = 2000.0, holdings = 10, change = NamedTuple(), target = 200.0,
        words = "all players start with 2,000 USD and 10 shares"))
    push!(budgets, (label = "c500", cash = 500.0, holdings = 10, change = NamedTuple(), target = 50.0,
        words = "all players start with 500 USD and 10 shares"))
    push!(budgets, (label = "c2000s20", cash = 2000.0, holdings = 20, change = NamedTuple(), target = 100.0,
        words = "all players start with 2,000 USD and 20 shares"))

    # the budgets in which the players who enter from the start of phase 2 on bring other cash -
    push!(budgets, (label = "new2000", cash = 1000.0, holdings = 10, change = (cash = 2000.0, holdings = 10),
        target = 200.0, words = "new players from phase 2 on bring 2,000 USD and 10 shares"))
    push!(budgets, (label = "new500", cash = 1000.0, holdings = 10, change = (cash = 500.0, holdings = 10),
        target = 50.0, words = "new players from phase 2 on bring 500 USD and 10 shares"))

    return budgets
end

"""
    pilot2qcount(q::Float64) -> Int64

Return the number of price-sensitive players per 225 new players that the chance q gives, rounded to a whole number.
The chance q is the chance that a new player is price-sensitive, a player who reads only the dealer's price. The case
names write the chance q = 20/225 as `q20` and the chance q = 0 as `q0`.

### Arguments
- `q::Float64`: the chance that a new player is price-sensitive.

### Returns
- `Int64`: the number `round(225 q)`, for example `20` for the chance q = 20/225.

### Example
```julia
pilot2qcount(20 / 225)   # 20
```

### Throws
- `InexactError`: when 225 q is not finite or lies outside the range of `Int64`.
"""
function pilot2qcount(q::Float64)::Int64
    return round(Int64, 225 * q)
end

"""
    pilot2qwords(q::Float64) -> String

Return the words that a plot uses for the chance q that a new player is price-sensitive: the number of price-sensitive
players per 225 new players as a fraction, or `"0"` when the chance q gives no price-sensitive player.

### Arguments
- `q::Float64`: the chance that a new player is price-sensitive.

### Returns
- `String`: the text of the chance q, `"20/225"` for the chance q = 20/225 and `"0"` for the chance q = 0.

### Example
```julia
pilot2qwords(20 / 225)   # "20/225"
pilot2qwords(0.0)        # "0"
```

### Throws
- `InexactError`: when 225 q is not finite or lies outside the range of `Int64`, as `pilot2qcount(...)` throws.
"""
function pilot2qwords(q::Float64)::String

    # the chance q = 0 has no fraction -
    count = pilot2qcount(q)
    if (count == 0)
        return "0"
    end

    return "$(count)/225"
end

"""
    pilot2leanwords(h::Float64) -> String

Return the words that a plot legend uses for the lean h of phase 2. The lean h of the entry mix favors Buy signals
when h > 0 and Sell signals when h < 0, and the entry mix is the distribution from which every new player draws its
policy, the rule that turns what a social player reads into a Buy, Hold, or Sell signal.

### Arguments
- `h::Float64`: the lean h of phase 2.

### Returns
- `String`: the words of the lean h, for example `"lean h = -0.5, a Sell lean"`, `"lean h = 0, no lean"`, or
  `"lean h = 0.5, a Buy lean"`.

### Example
```julia
pilot2leanwords(0.5)   # "lean h = 0.5, a Buy lean"
```

### Throws
- `InexactError`: when the lean h is a whole number outside the range of `Int64`, as `numberlabel(...)` throws.
"""
function pilot2leanwords(h::Float64)::String

    # the sign of the lean h names the side that the lean favors -
    side = "no lean"
    if (h < 0.0)
        side = "a Sell lean"
    elseif (h > 0.0)
        side = "a Buy lean"
    end

    return "lean h = $(numberlabel(h)), $(side)"
end

"""
    pilot2cases(; side::Int64 = 256, shrink::Int64 = 1) -> Vector

Return the 144 cases of pilot 2. Each case runs three phases: `div(5000, shrink)` steps with the lean h = 0, then
`div(2000, shrink)` steps with the lean h of the case, then `div(18000, shrink)` steps with the lean h = 0. The lean h
is the setting of the entry mix that favors Buy signals when h > 0 and Sell signals when h < 0, and the entry mix is
the distribution from which every new player draws its policy, the rule that turns what a social player reads into a
Buy, Hold, or Sell signal. Every case uses the exit rule `"empty"`, the conformity J = 0, and a dealer that starts at
the price of 100 USD per share. The chance q that a new player is price-sensitive holds for the whole run, so the
settings of the case carry the chance q. The budget of a case sets the cash and the shares of the starting players in
the settings, and the budgets `"new2000"` and `"new500"` also set the cash and the shares of the players who enter
from the start of phase 2 on (see `pilot2budgets()`).

The loops run over the budget in the order of `pilot2budgets()`, then the lean h = -0.5, 0, and 0.5, the chance
q = 20/225 and q = 0, the graph `"preferential"` and `"grid"`, and the replicate r = 1 and 2, with the replicate
innermost.

### Arguments
- `side::Int64`: the number of traders along one side of the square of traders; the default is `256`.
- `shrink::Int64`: the number that divides every number of steps of a phase; the default is `1`.

### Returns
- `Vector`: the 144 cases, each a NamedTuple that `pilot2case(...)` builds.

### Example
```julia
cases = pilot2cases(; side = 16, shrink = 100);
cases[1].name   # "base-h-0.5-q20-preferential-r1"
```

### Throws
- `ArgumentError`: when `shrink` is less than 1 or greater than 2000, because phase 2 needs at least one step.
"""
function pilot2cases(; side::Int64 = 256, shrink::Int64 = 1)::Vector

    # check that every phase keeps at least one step; phase 2, the shortest phase, has 2000 steps -
    if (shrink < 1 || shrink > 2000)
        throw(ArgumentError("shrink must lie between 1 and 2000, but it is $(shrink)"))
    end
    steps = [div(5000, shrink), div(2000, shrink), div(18000, shrink)]

    # one case for each budget, lean h, chance q, graph, and replicate, with the replicate innermost -
    cases = NamedTuple[]
    for budget in pilot2budgets()
        for h in [-0.5, 0.0, 0.5]
            for q in [20 / 225, 0.0]
                for kind in ["preferential", "grid"]
                    for r in [1, 2]
                        factors = (budget = budget.label, h = h, q = q, kind = kind, r = r, target = budget.target)
                        push!(cases, pilot2case(factors, budget, side, steps))
                    end
                end
            end
        end
    end

    return cases
end

"""
    pilot2case(factors::NamedTuple, budget::NamedTuple, side::Int64, steps::Vector{Int64}) -> NamedTuple

Return one case of pilot 2, built from its factors. The settings of the case are the baseline settings with the side
`side`, the graph `factors.kind`, the exit rule `"empty"`, the conformity J = 0, the dealer's starting price of
100 USD per share, the chance `factors.q` that a new player is price-sensitive, the cash and the shares of the
starting players from `budget`, and the graph seed and the market seed set to the replicate `factors.r`. The case runs
three phases of `steps[1]`, `steps[2]`, and `steps[3]` steps. Phase 2 names the lean h of the case and, for the
budgets `"new2000"` and `"new500"`, the budget `budget.change` of the players who enter from the start of phase 2 on.
Phase 3 names the lean h = 0. A phase keeps every setting that it does not name from the phase before it, so the
budget of phase 2 holds in phase 3 too. The case takes a snapshot of every player at the last step of each phase. The
name of the case joins with `-` the budget, the lean h after `h`, the chance q after `q` and written as the count of
`pilot2qcount(...)`, the graph, and the replicate after `r`.

### Arguments
- `factors::NamedTuple`: the factors of the case, with the fields `budget`, `h`, `q`, `kind`, `r`, and `target`.
- `budget::NamedTuple`: the budget of the case, one entry of `pilot2budgets()`, with the fields `cash`, `holdings`,
  and `change`.
- `side::Int64`: the number of traders along one side of the square of traders.
- `steps::Vector{Int64}`: the number of steps of each of the three phases.

### Returns
- `NamedTuple`: the case, with the fields `name`, `settings`, `phases`, `snapshots`, and `factors`. The runner reads
  the first four fields, and the summary reads the field `factors`.

### Example
```julia
factors = (budget = "new2000", h = 0.5, q = 0.0, kind = "grid", r = 2, target = 200.0);
case = pilot2case(factors, pilot2budgets()[5], 16, [50, 20, 180]);
case.name        # "new2000-h0.5-q0-grid-r2"
case.phases[2]   # (steps = 20, lean = 0.5, cash = 2000.0, holdings = 10)
```

### Throws
- `InexactError`: when the lean h is a whole number outside the range of `Int64`, as `numberlabel(...)` throws, or
  when 225 q is not finite or lies outside the range of `Int64`, as `pilot2qcount(...)` throws.
"""
function pilot2case(factors::NamedTuple, budget::NamedTuple, side::Int64, steps::Vector{Int64})::NamedTuple

    # the settings: the baseline, the side, the graph, the exit rule, J = 0, the dealer, q, the budget, and the seeds -
    settings = merge(baselinesettings(), (side = side, kind = factors.kind, exit = "empty", conformity = 0.0,
        price = 100.0, pricesensitive = factors.q, cash = budget.cash, holdings = budget.holdings))
    settings = withreplicate(settings, factors.r)

    # three phases: no lean, the lean h with the budget of new players, then no lean again -
    phases = [(steps = steps[1],), merge((steps = steps[2], lean = factors.h), budget.change),
        (steps = steps[3], lean = 0.0)]

    # a snapshot at the last step of each phase -
    snapshots = phaseends(phases)

    # the name joins the budget, the lean h, the chance q, the graph, and the replicate -
    name = join([factors.budget, "h" * numberlabel(factors.h), "q" * string(pilot2qcount(factors.q)), factors.kind,
        "r" * string(factors.r)], "-")

    return (name = name, settings = settings, phases = phases, snapshots = snapshots, factors = factors)
end

"""
    pilot2extreme(price::AbstractVector{Float64}, reference::Float64, window::UnitRange{Int64}) -> Tuple{Float64, Int64}

Return the price farthest from a reference price over the steps of a window, and its step. The distance of a price is
`abs(price - reference)`, and of two steps with the same distance, the earlier step wins. Entry `k` of `price` belongs
to step `k`, as in the record of a run.

### Arguments
- `price::AbstractVector{Float64}`: one price per step, the column `price` of the record.
- `reference::Float64`: the reference price, for example the level before the lean.
- `window::UnitRange{Int64}`: the steps of the window.

### Returns
- `Tuple{Float64, Int64}`: the price farthest from `reference` over `window`, and its step.

### Example
```julia
pilot2extreme([100.0, 90.0, 130.0, 60.0], 100.0, 2:3)   # (130.0, 3)
```

### Throws
- `ArgumentError`: when the window holds no step.
- `BoundsError`: when a step of the window lies outside `price`.
"""
function pilot2extreme(price::AbstractVector{Float64}, reference::Float64,
    window::UnitRange{Int64})::Tuple{Float64, Int64}

    # a window with no step has no extreme -
    if (isempty(window) == true)
        throw(ArgumentError("the window $(window) holds no step"))
    end

    # keep the step whose price lies farthest from the reference, the earlier step on a tie -
    beststep = first(window)
    bestdistance = abs(price[beststep] - reference)
    for k in window
        distance = abs(price[k] - reference)
        if (distance > bestdistance)
            bestdistance = distance
            beststep = k
        end
    end

    return (price[beststep], beststep)
end

"""
    pilot2row(case::NamedTuple, loaded::NamedTuple) -> NamedTuple

Return the summary row of one saved case. The docstring of `pilot2summary(...)` describes each column of the row. The
function reads the value of step `k` from row `k` of the record, and the function `pilot2summary(...)` checks that
layout with `checksavedcase(...)` before each call of `pilot2row(...)`.

### Arguments
- `case::NamedTuple`: the case, with the fields `name` and `factors`, as `pilot2case(...)` builds it.
- `loaded::NamedTuple`: the saved run of the case, as `loadcase(...)` returns it.

### Returns
- `NamedTuple`: the summary row, with the fields `name`, the five factors `budget`, `h`, `q`, `kind`, and `r`, the
  target, and the measures of the case.

### Example
```julia
folder = mktempdir();
case = pilot2cases(; side = 16, shrink = 100)[1];
runcases([case], folder; binevery = 100);
row = pilot2row(case, loadcase(joinpath(folder, case.name)));
```

### Throws
- `BoundsError`: when the saved case has fewer than three phases, or when the record holds fewer rows than the last
  step of phase 3.
"""
function pilot2row(case::NamedTuple, loaded::NamedTuple)::NamedTuple

    # the record, the prices, and the last step of each phase -
    record = loaded.record
    price = record.price
    ends = phaseends(loaded.phases)
    T1 = ends[1]
    T2 = ends[2]
    T3 = ends[3]

    # the last fifth of phase 1 and the last tenth of phase 3, placed from the phase ends, and the tenth of phase 3
    # just before its last tenth -
    before = lastpart(T1, T1, 5)
    after = lastpart(T3, T3 - T2, 10)
    previous = (first(after) - length(after)):(first(after) - 1)

    # the median price before the lean, the price at the end of the lean, and the median price at the end -
    levelbefore = windowmedian(price, before)
    priceeventend = price[T2]
    levelend = windowmedian(price, after)

    # how far the lean moved the price by the end of phase 2, and the price farthest from the level before the lean
    # over phase 2 only -
    eventmove = log(priceeventend / levelbefore)
    (eventextreme, eventextremestep) = pilot2extreme(price, levelbefore, (T1 + 1):T2)

    # the price farthest from the level before the lean, over every step after phase 1 -
    (extreme, extremestep) = pilot2extreme(price, levelbefore, (T1 + 1):T3)

    # the median price over the tenth of phase 3 before its last tenth, and the log change from that tenth to the last
    # tenth, which shows whether the price is still moving at the end of the run -
    levelprev = windowmedian(price, previous)
    trendend = log(levelend / levelprev)

    # the level at the end against the cash per share of a new player, and against the level before the lean -
    factors = case.factors
    ratio = levelend / factors.target
    drift = log(levelend / levelbefore)

    # the steps after the lean until the price has covered half of the distance to the level at the end; a case with
    # the lean h = 0 has no lean to return from, so its half return stays missing -
    halfreturn = missing
    if (factors.h != 0.0)
        halfreturn = halfreturnstep(price, levelend, T2)
    end

    # the players who left in phase 2 and in phase 3 -
    leftevent = sum(record.left[(T1 + 1):T2])
    leftafter = sum(record.left[(T2 + 1):T3])

    # the number of price-sensitive players at the end, and the highest and the lowest price of the run -
    pricesensitiveend = record.pricesensitive[T3]
    pricemax = maximum(price[1:T3])
    pricemin = minimum(price[1:T3])

    # collect the row -
    return (name = case.name, budget = factors.budget, h = factors.h, q = factors.q, kind = factors.kind, r = factors.r,
        target = factors.target, levelbefore = levelbefore, priceeventend = priceeventend, eventmove = eventmove,
        eventextreme = eventextreme, eventextremestep = eventextremestep, extreme = extreme, extremestep = extremestep,
        levelprev = levelprev, levelend = levelend, trendend = trendend, ratio = ratio, halfreturn = halfreturn,
        drift = drift, leftevent = leftevent, leftafter = leftafter, pricesensitiveend = pricesensitiveend,
        pricemax = pricemax, pricemin = pricemin)
end

"""
    pilot2summary(folder::String, cases::Vector) -> DataFrame

Return the summary table of pilot 2, one row per case, read from the runs that `runcases(...)` saved into the folder
`folder`. Before the function reads a case, the function `checksavedcase(...)` checks that the saved settings and the
saved phases equal the settings and the phases of the case. T1, T2, and T3 are the last steps of phases 1, 2, and 3,
from `phaseends(...)`; phase 2 holds the lean h, and phase 3 has no lean. The last fifth of phase 1 is the window
`lastpart(T1, T1, 5)`, the last tenth of phase 3 is the window `w = lastpart(T3, T3 - T2, 10)`, and the tenth of
phase 3 before its last tenth is the steps `first(w) - length(w)` to `first(w) - 1`. The columns of the summary table
are:

- `name`: the name of the case, which is also the name of its folder.
- `budget`, `h`, `q`, `kind`, `r`: the factors of the case, from the field `factors` of the case. The budget is the
  cash and the shares that a player brings into the market, the lean h favors Buy signals when h > 0 and Sell signals
  when h < 0, and the chance q is the chance that a new player is price-sensitive.
- `target`: the cash per share of a new player in phases 2 and 3, the starting cash of a new player divided by its
  starting shares.
- `levelbefore`: the median price over the last fifth of phase 1.
- `priceeventend`: the price at T2, the last step of the lean.
- `eventmove`: how far the lean moved the price by the end of phase 2, `log(priceeventend / levelbefore)`.
- `eventextreme`, `eventextremestep`: the price farthest from `levelbefore`, the largest `abs(price - levelbefore)`,
  over phase 2 only, the steps T1 + 1 to T2, and its step.
- `extreme`, `extremestep`: the price farthest from `levelbefore` over the steps T1 + 1 to T3, and its step.
- `levelprev`: the median price over the tenth of phase 3 before its last tenth.
- `levelend`: the median price over the last tenth of phase 3.
- `trendend`: the log change from the tenth before the last tenth of phase 3 to the last tenth,
  `log(levelend / levelprev)`, which shows whether the price is still moving at the end of the run.
- `ratio`: the level at the end against the target, `levelend / target`.
- `halfreturn`: the value of `halfreturnstep(price, levelend, T2)`, the number of steps after T2 until the price has
  covered half of the distance from its value at T2 to `levelend`; `missing` when the lean h is 0, and `missing` when
  the price does not cover half of the distance by T3.
- `drift`: the log change of the level, `log(levelend / levelbefore)`.
- `leftevent`, `leftafter`: the number of players who left in phase 2 and in phase 3.
- `pricesensitiveend`: the number of price-sensitive players at T3, the record column `pricesensitive`.
- `pricemax`, `pricemin`: the highest and the lowest price of the run, which show whether the price reached the
  starting cash of a new player.

### Arguments
- `folder::String`: the folder that holds one folder per case.
- `cases::Vector`: the cases, each with the fields `name`, `settings`, `phases`, and `factors`, as `pilot2cases(...)`
  returns them.

### Returns
- `DataFrame`: the summary table, one row per case, in the order of `cases`.

### Example
```julia
folder = mktempdir();
cases = pilot2cases(; side = 16, shrink = 100)[1:8];
runcases(cases, folder; binevery = 100);
table = pilot2summary(folder, cases);
```

### Throws
- `ArgumentError`: when the folder of a case holds no file `done`, as `loadcase(...)` throws, or when the saved
  settings, the saved phases, or the record of a case do not match the case, as `checksavedcase(...)` throws.
"""
function pilot2summary(folder::String, cases::Vector)::DataFrame

    # the summary table, with a column type for each column -
    table = DataFrame(name = String[], budget = String[], h = Float64[], q = Float64[], kind = String[], r = Int64[],
        target = Float64[], levelbefore = Float64[], priceeventend = Float64[], eventmove = Float64[],
        eventextreme = Float64[], eventextremestep = Int64[], extreme = Float64[], extremestep = Int64[],
        levelprev = Float64[], levelend = Float64[], trendend = Float64[], ratio = Float64[],
        halfreturn = Union{Missing, Int64}[], drift = Float64[], leftevent = Int64[], leftafter = Int64[],
        pricesensitiveend = Int64[], pricemax = Float64[], pricemin = Float64[])

    # read each case, check that its saved run matches it, and add its row -
    for case in cases
        loaded = loadcase(joinpath(folder, case.name))
        checksavedcase(loaded, case)
        push!(table, pilot2row(case, loaded))
    end

    return table
end

"""
    pilot2verdict(summary::DataFrame) -> DataFrame

Return the verdict table of pilot 2: one row for each combination of budget, chance q, and graph that the summary table
holds, in the order in which the combinations first appear in the summary table. The budget is the cash and the shares
that a player brings into the market, and the chance q is the chance that a new player is price-sensitive. The
replicates are the values of the column `r` of the whole summary table. The columns of the verdict table are:

- `budget`, `q`, `kind`: the factors of the row.
- `target`: the cash per share of a new player, from the first row of the combination in the summary table.
- `levelsell`, `levelnone`, `levelbuy`: the mean over the replicates of `levelend`, the median price over the last
  tenth of phase 3, for the lean h = -0.5 (a Sell lean), h = 0 (no lean), and h = 0.5 (a Buy lean), in that order.
- `ratiosell`, `rationone`, `ratiobuy`: each of the three levels divided by `target`.
- `returns`: `true` when all three ratios lie in the closed range from 0.8 to 1.25, that is, when the price ends near
  the cash per share of a new player after a Sell lean, with no lean, and after a Buy lean; `false` otherwise.
- `movesell`, `movebuy`: the mean over the replicates of `eventmove`, how far the lean moved the price by the end of
  phase 2, for the lean h = -0.5 and h = 0.5. A ratio near 1 after a lean that hardly moved the price says that the
  price never left the level, not that the price returned to the level.
- `trendsell`, `trendnone`, `trendbuy`: the mean over the replicates of `trendend`, the log change between the last two
  tenths of phase 3, for the lean h = -0.5, h = 0, and h = 0.5, in that order.
- `settled`: `true` when all three trends lie in the closed range from -0.01 to 0.01, that is, when the price no
  longer moves at the end of the run after any of the three leans; `false` otherwise.

A column whose value needs a case that the summary table does not hold is `missing`, and so is `returns` when one of
the three ratios is `missing`, and `settled` when one of the three trends is `missing`, so a summary of a smoke run,
in which some cases are absent, gives a verdict table without an error.

### Arguments
- `summary::DataFrame`: a table with the columns `budget`, `h`, `q`, `kind`, `r`, `target`, `levelend`, `eventmove`,
  and `trendend`, for example the summary table of `pilot2summary(...)`.

### Returns
- `DataFrame`: the verdict table, with the columns `budget`, `q`, `kind`, `target`, `levelsell`, `levelnone`,
  `levelbuy`, `ratiosell`, `rationone`, `ratiobuy`, `returns`, `movesell`, `movebuy`, `trendsell`, `trendnone`,
  `trendbuy`, and `settled`.

### Example
```julia
verdict = pilot2verdict(pilot2summary(folder, cases));
```

### Throws
- `ArgumentError`: when two rows of the summary table have the same factors, or when the summary table lacks one of
  the nine columns that the verdict reads.
"""
function pilot2verdict(summary::DataFrame)::DataFrame

    # the row of each combination of factors, with the key (budget, h, q, kind, r), and the replicates of the pilot -
    index = factorindex(summary, [:budget, :h, :q, :kind, :r])
    replicates = sort(unique(summary.r))

    # the combinations of budget, chance q, and graph, in the order of the summary, with the target of each -
    combinations = Tuple{String, Float64, String}[]
    targets = Dict{Tuple{String, Float64, String}, Float64}()
    for k in 1:nrow(summary)
        combination = (String(summary.budget[k]), Float64(summary.q[k]), String(summary.kind[k]))
        if ((combination in combinations) == false)
            push!(combinations, combination)
            targets[combination] = Float64(summary.target[k])
        end
    end

    # the verdict table; every column that needs a case can be missing -
    verdict = DataFrame(budget = String[], q = Float64[], kind = String[], target = Float64[],
        levelsell = Union{Missing, Float64}[], levelnone = Union{Missing, Float64}[],
        levelbuy = Union{Missing, Float64}[], ratiosell = Union{Missing, Float64}[],
        rationone = Union{Missing, Float64}[], ratiobuy = Union{Missing, Float64}[], returns = Union{Missing, Bool}[],
        movesell = Union{Missing, Float64}[], movebuy = Union{Missing, Float64}[],
        trendsell = Union{Missing, Float64}[], trendnone = Union{Missing, Float64}[],
        trendbuy = Union{Missing, Float64}[], settled = Union{Missing, Bool}[])

    # one row for each combination -
    for combination in combinations

        # the factors of the combination, and its target -
        (budget, q, kind) = combination
        target = targets[combination]

        # the means over the replicates of the level at the end, the move during the lean, and the trend at the end,
        # and the ratio of the level to the target, for each lean h -
        levels = Union{Missing, Float64}[]
        ratios = Union{Missing, Float64}[]
        moves = Union{Missing, Float64}[]
        trends = Union{Missing, Float64}[]
        for h in [-0.5, 0.0, 0.5]
            values = Union{Missing, Float64}[]
            eventmoves = Union{Missing, Float64}[]
            endtrends = Union{Missing, Float64}[]
            for r in replicates
                key = (budget, h, q, kind, r)
                push!(values, factorvalue(summary, index, key, :levelend))
                push!(eventmoves, factorvalue(summary, index, key, :eventmove))
                push!(endtrends, factorvalue(summary, index, key, :trendend))
            end

            # mean(...) gives missing when a replicate is absent, and so does the ratio -
            level = mean(values)
            push!(levels, level)
            push!(ratios, level / target)
            push!(moves, mean(eventmoves))
            push!(trends, mean(endtrends))
        end

        # check whether every lean h has its ratio -
        complete = true
        for ratio in ratios
            if (ismissing(ratio) == true)
                complete = false
            end
        end

        # returns: every ratio lies in the closed range from 0.8 to 1.25 -
        returns = missing
        if (complete == true)
            returns = true
            for ratio in ratios
                if (ratio < 0.8 || ratio > 1.25)
                    returns = false
                end
            end
        end

        # settled: every trend is known and lies in the closed range from -0.01 to 0.01 -
        settled = missing
        known = true
        for trend in trends
            if (ismissing(trend) == true)
                known = false
            end
        end
        if (known == true)
            settled = true
            for trend in trends
                if (abs(trend) > 0.01)
                    settled = false
                end
            end
        end

        # collect the row; the move of the lean h = 0 is not a column, because no lean moved the price -
        push!(verdict, (budget = budget, q = q, kind = kind, target = target, levelsell = levels[1],
            levelnone = levels[2], levelbuy = levels[3], ratiosell = ratios[1], rationone = ratios[2],
            ratiobuy = ratios[3], returns = returns, movesell = moves[1], movebuy = moves[3], trendsell = trends[1],
            trendnone = trends[2], trendbuy = trends[3], settled = settled))
    end

    return verdict
end

"""
    pilot2graphwords(kind::String) -> String

Return the words that a plot title uses for a graph of pilot 2.

### Arguments
- `kind::String`: the graph, `"preferential"` or `"grid"`.

### Returns
- `String`: the words of the graph, `"preferential-attachment graph"` or `"grid graph"`; any other graph comes back
  unchanged.

### Example
```julia
pilot2graphwords("grid")   # "grid graph"
```
"""
function pilot2graphwords(kind::String)::String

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
    pilot2priceplot(folder::String, summary::DataFrame, kind::String, q::Float64, figs::String) -> Vector{String}

Write the price plot of one graph and one chance q, the chance that a new player is price-sensitive. The plot has one
panel for each budget with a case in the summary table, stacked from top to bottom in the order of `pilot2budgets()`.
The budget is the cash and the shares that a player brings into the market. Each panel draws the price against the
step on the graph `kind`, replicate 1, with one line for each lean h of -0.5, 0, and 0.5 that the summary table holds.
A shaded band marks phase 2, the steps in which new players draw their policies with the lean h; the policy of a
player is the rule that turns what a social player reads into a Buy, Hold, or Sell signal. A dashed horizontal line
marks the cash per share of a new player, the starting cash of a new player divided by its starting shares. For the
budgets `"new2000"` and `"new500"`, the dashed line starts at the first step of phase 2, because a new player who
enters before that step brings 1,000 USD and 10 shares; for the other budgets, the dashed line spans the run.

### Arguments
- `folder::String`: the folder that holds one folder per case.
- `summary::DataFrame`: the summary table of `pilot2summary(...)`.
- `kind::String`: the graph, `"preferential"` or `"grid"`.
- `q::Float64`: the chance that a new player is price-sensitive.
- `figs::String`: the folder of the plot files.

### Returns
- `Vector{String}`: the path of the file `pilot2-price-<kind>-q<count>.png` in the folder `figs`, where the count is
  the number of price-sensitive players per 225 new players, or an empty vector when the summary table holds none of
  the cases of the plot.

### Example
```julia
paths = pilot2priceplot(folder, table, "grid", 20 / 225, mktempdir());
```

### Throws
- `ArgumentError`: when two rows of the summary table have the same factors, as `factorindex(...)` throws, or when the
  folder of a plotted case holds no file `done`, as `loadcase(...)` throws.
- `InexactError`: when 225 q is not finite or lies outside the range of `Int64`, as `pilot2qcount(...)` throws.
"""
function pilot2priceplot(folder::String, summary::DataFrame, kind::String, q::Float64, figs::String)::Vector{String}

    # the row of each combination of factors, with the key (budget, h, q, kind, r), and the lean h and the color of
    # each line -
    index = factorindex(summary, [:budget, :h, :q, :kind, :r])
    leans = [-0.5, 0.0, 0.5]
    colors = [:firebrick, :steelblue, :forestgreen]

    # one panel for each budget with at least one case -
    panels = []
    for budget in pilot2budgets()

        # the saved runs of the three leans h, on the graph kind, replicate 1 -
        runs = []
        runleans = Int64[]
        for c in eachindex(leans)
            key = (budget.label, leans[c], q, kind, 1)
            if (haskey(index, key) == true)
                push!(runs, loadcase(joinpath(folder, summary.name[index[key]])))
                push!(runleans, c)
            end
        end

        # a budget with no case has no panel -
        if (isempty(runs) == true)
            continue
        end

        # the panel, and the band of phase 2, drawn first so that the lines lie on top of the band -
        title = "$(budget.words) (cash per share of a new player: $(numberlabel(budget.target)) USD per share)\n" *
            "$(pilot2graphwords(kind)), replicate 1, chance q = $(pilot2qwords(q)) that a new player is " *
            "price-sensitive"
        panel = plot(; xlabel = "step", ylabel = "price (USD per share)", title = title, titlefontsize = 9,
            guidefontsize = 9, legend = :outerright, legendfontsize = 8)
        ends = phaseends(runs[1].phases)
        vspan!(panel, [ends[1], ends[2]]; label = "phase 2, new players draw their policies with the lean h",
            color = :gray, alpha = 0.2, linewidth = 0)

        # one line for each lean h, in the same color in every panel -
        for k in eachindex(runs)
            c = runleans[k]
            plot!(panel, runs[k].record.step, runs[k].record.price; label = pilot2leanwords(leans[c]),
                color = colors[c], linewidth = 1)
        end

        # the cash per share of a new player, from the first step of phase 2 when phase 2 changes the budget of new
        # players, and over the whole run otherwise -
        start = 1
        if (isempty(budget.change) == false)
            start = ends[1] + 1
        end
        plot!(panel, [start, ends[end]], [budget.target, budget.target]; label = "cash per share of a new player",
            color = :black, linestyle = :dash)
        push!(panels, panel)
    end

    # no panel: the summary table holds none of the cases of the plot -
    paths = String[]
    if (isempty(panels) == true)
        return paths
    end

    # stack the panels from top to bottom, and write the file -
    path = joinpath(figs, "pilot2-price-$(kind)-q$(pilot2qcount(q)).png")
    savefig(plot(panels...; layout = (length(panels), 1), size = (1300, 380 * length(panels)), margin = 5Plots.mm),
        path)
    push!(paths, path)

    return paths
end

"""
    pilot2levelplot(summary::DataFrame, path::String) -> Bool

Write the plot of the level at the end, `levelend`, against the target, the cash per share of a new player, for every
case of the summary table, on logarithmic axes. The budget of a player is the cash and the shares that the player
brings into the market. The plot has one row of panels for each lean h of -0.5, 0, and 0.5 that the summary table
holds, and one column of panels for each group of budgets with a case in the summary table:

- The budgets of the first group change the cash of every player: the budgets `"c500"`, `"base"`, and `"c2000"`, with
  the targets 50, 100, and 200 USD per share.
- The budgets of the second group reach the same three targets in another way: the budgets `"new500"`, `"c2000s20"`,
  and `"new2000"`.

Each panel holds one budget per target, so each point sits at the target of its case. The shape and the color of a
point name its budget. A filled point has the chance q = 20/225 that a new player is price-sensitive, and an open point
has the chance q = 0. Each panel holds the cases of both graphs and both replicates. A solid line marks
`levelend = target`, and two dashed lines mark 0.8 and 1.25 times the target, the range that the column `returns` of
`pilot2verdict(...)` needs. A row of the summary table whose budget is not one of the six budgets of
`pilot2budgets()` is not drawn.

### Arguments
- `summary::DataFrame`: a table with the columns `budget`, `h`, `q`, `target`, and `levelend`, for example the
  summary table of `pilot2summary(...)`.
- `path::String`: the path of the PNG file.

### Returns
- `Bool`: `true` when the function wrote the file, and `false` when the summary table holds no case of the six budgets
  with a lean h of -0.5, 0, or 0.5.

### Example
```julia
pilot2levelplot(table, joinpath(mktempdir(), "pilot2-level-target.png"))
```

### Throws
- `ArgumentError`: when the summary table lacks one of the five columns that the plot reads.
"""
function pilot2levelplot(summary::DataFrame, path::String)::Bool

    # the leans h with at least one case -
    leans = Float64[]
    for h in [-0.5, 0.0, 0.5]
        for k in 1:nrow(summary)
            if (summary.h[k] == h && (h in leans) == false)
                push!(leans, h)
            end
        end
    end

    # the two groups of budgets, each with one budget per target, and the groups with at least one case -
    groups = [(labels = ["c500", "base", "c2000"], title = "budgets that change the cash of every player"),
        (labels = ["new500", "c2000s20", "new2000"], title = "budgets that reach the same targets another way")]
    present = NamedTuple[]
    for group in groups
        found = false
        for k in 1:nrow(summary)
            if ((String(summary.budget[k]) in group.labels) == true)
                found = true
            end
        end
        if (found == true)
            push!(present, group)
        end
    end

    # no case: the plot has nothing to draw -
    if (isempty(leans) == true || isempty(present) == true)
        return false
    end

    # the shape and the color of each budget, in the order of pilot2budgets() -
    budgets = pilot2budgets()
    shapes = [:circle, :rect, :diamond, :utriangle, :dtriangle, :pentagon]
    swatches = palette(:default)

    # the ends of the reference lines, and the tick marks of the horizontal axis -
    ends = [40.0, 250.0]
    xticks = ([50.0, 100.0, 200.0], ["50", "100", "200"])

    # the range of the vertical axis, which holds the reference lines and every level at the end, with a margin -
    low = 0.8 * ends[1]
    high = 1.25 * ends[2]
    for k in 1:nrow(summary)
        if (summary.levelend[k] < low)
            low = summary.levelend[k]
        end
        if (summary.levelend[k] > high)
            high = summary.levelend[k]
        end
    end
    low = low / 1.1
    high = high * 1.1

    # the tick marks of the vertical axis inside its range, because the plot draws a tick mark outside the range at
    # a wrong place -
    yvalues = Float64[]
    ylabels = String[]
    for value in [0.1, 0.2, 0.5, 1.0, 2.0, 5.0, 10.0, 20.0, 50.0, 100.0, 200.0, 500.0, 1000.0, 2000.0, 5000.0, 10000.0]
        if (value >= low && value <= high)
            push!(yvalues, value)
            push!(ylabels, numberlabel(value))
        end
    end

    # one panel for each lean h and each group of budgets, filled row by row -
    panels = []
    for h in leans
        for group in present
            title = "$(group.title)\n$(pilot2leanwords(h)) in phase 2, both graphs, replicates 1 and 2"
            panel = plot(; xscale = :log10, yscale = :log10, xticks = xticks, yticks = (yvalues, ylabels),
                xlims = (ends[1], ends[2]), ylims = (low, high),
                xlabel = "cash per share of a new player (USD per share)",
                ylabel = "median price over the last tenth\nof phase 3 (USD per share)", title = title,
                titlefontsize = 9, guidefontsize = 8, legend = :outerright, legendfontsize = 7)

            # the line levelend = target, and the range in which the column returns of the verdict counts the price as
            # returned -
            plot!(panel, ends, ends; label = "price level at the end = cash per share of a new player", color = :black)
            plot!(panel, ends, 0.8 .* ends; label = "0.8 and 1.25 times the cash per share, the range in which the " *
                "verdict counts the price as returned", color = :gray, linestyle = :dash)
            plot!(panel, ends, 1.25 .* ends; label = "", color = :gray, linestyle = :dash)

            # the points and the legend entry of each budget of the group -
            for b in eachindex(budgets)
                if ((budgets[b].label in group.labels) == false)
                    continue
                end
                swatch = swatches[mod1(b, length(swatches))]
                for q in [20 / 225, 0.0]
                    xs = Float64[]
                    ys = Float64[]
                    for k in 1:nrow(summary)
                        if (summary.budget[k] == budgets[b].label && summary.h[k] == h && summary.q[k] == q)
                            push!(xs, summary.target[k])
                            push!(ys, summary.levelend[k])
                        end
                    end

                    # a filled point for the chance q = 20/225, and an open point for the chance q = 0 -
                    face = swatch
                    if (q == 0.0)
                        face = :white
                    end
                    if (isempty(xs) == false)
                        scatter!(panel, xs, ys; markershape = shapes[b], markercolor = face, markerstrokecolor = swatch,
                            markerstrokewidth = 1.5, markersize = 5, label = "")
                    end
                end
                scatter!(panel, [NaN], [NaN]; markershape = shapes[b], markercolor = swatch, markerstrokecolor = swatch,
                    markersize = 5, label = budgets[b].words)
            end

            # the legend entries of the two values of the chance q -
            scatter!(panel, [NaN], [NaN]; markershape = :circle, markercolor = :black, markerstrokecolor = :black,
                markersize = 5, label = "filled point: chance q = 20/225 that a new player is price-sensitive")
            scatter!(panel, [NaN], [NaN]; markershape = :circle, markercolor = :white, markerstrokecolor = :black,
                markersize = 5, label = "open point: chance q = 0")
            push!(panels, panel)
        end
    end

    # one row of panels for each lean h and one column for each group, and write the file -
    rows = length(leans)
    columns = length(present)
    savefig(plot(panels...; layout = (rows, columns), size = (1050 * columns, 450 * rows), margin = 5Plots.mm,
        left_margin = 10Plots.mm), path)
    return true
end

"""
    pilot2plots(folder::String, summary::DataFrame) -> Vector{String}

Write every plot of pilot 2 into the folder `joinpath(folder, "figs")`: the price plot of `pilot2priceplot(...)` for
the preferential-attachment graph and for the grid, each with the chance q = 20/225 and with the chance q = 0 that a
new player is price-sensitive, and the plot of the level at the end against the cash per share of a new player of
`pilot2levelplot(...)`. A plot whose cases are all absent from the
summary table is not written.

### Arguments
- `folder::String`: the folder that holds one folder per case.
- `summary::DataFrame`: the summary table of `pilot2summary(...)`.

### Returns
- `Vector{String}`: the paths of the files that the function wrote.

### Example
```julia
paths = pilot2plots(folder, pilot2summary(folder, cases));
```

### Throws
- `ArgumentError`: when two rows of the summary table have the same factors, when the folder of a plotted case holds
  no file `done`, or when the summary table lacks a column that a plot reads, as `pilot2priceplot(...)` and
  `pilot2levelplot(...)` throw.
"""
function pilot2plots(folder::String, summary::DataFrame)::Vector{String}

    # the folder of the plot files -
    figs = joinpath(folder, "figs")
    mkpath(figs)

    # the price plot of each graph and each chance q -
    paths = String[]
    for kind in ["preferential", "grid"]
        for q in [20 / 225, 0.0]
            append!(paths, pilot2priceplot(folder, summary, kind, q, figs))
        end
    end

    # the plot of the level at the end against the cash per share of a new player -
    path = joinpath(figs, "pilot2-level-target.png")
    if (pilot2levelplot(summary, path) == true)
        push!(paths, path)
    end

    return paths
end

"""
    main() -> Nothing

Run pilot 2 and print its verdict table. With the command-line argument `smoke`, the function runs the first 8 cases
of `pilot2cases(; side = 16, shrink = 100)` into a temporary folder and writes no result table. With no argument,
the function runs every case of `pilot2cases()` that is not done into `studies/pilots/output/pilot2/`, and writes
`pilot2-summary.csv` and `pilot2-verdict.csv` into `studies/pilots/results/`. In both runs, the runner reads the bins
of the social players every 100 steps, and the function then draws the plots of `pilot2plots(...)`, prints the
verdict table in full, and prints the line `pilot 2 finished`.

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
  `pilot2summary(...)`, or `pilot2plots(...)` throws.
"""
function main()

    # check the number of threads, because a pilot runs on at most 10 threads -
    checkthreads()

    # the cases and the folder of the runs: a smoke run with the argument smoke, the full pilot with no argument -
    smoke = issmoke(ARGS)
    if (smoke == true)
        cases = pilot2cases(; side = 16, shrink = 100)[1:8]
        folder = mktempdir()
    else
        cases = pilot2cases()
        folder = joinpath(@__DIR__, "output", "pilot2")
    end

    # run every case that is not done, with a row of the bins table every 100 steps -
    runcases(cases, folder; binevery = 100)

    # the summary table and the verdict table -
    table = pilot2summary(folder, cases)
    verdict = pilot2verdict(table)

    # write the two result tables, except in a smoke run -
    if (smoke == false)
        results = joinpath(@__DIR__, "results")
        mkpath(results)
        CSV.write(joinpath(results, "pilot2-summary.csv"), table)
        CSV.write(joinpath(results, "pilot2-verdict.csv"), verdict)
    end

    # draw the plots -
    pilot2plots(folder, table)

    # print the verdict table in full -
    show(stdout, verdict; allrows = true, allcols = true)
    println()
    println("pilot 2 finished")

    return nothing
end

if (abspath(PROGRAM_FILE) == @__FILE__)
    main()
end
