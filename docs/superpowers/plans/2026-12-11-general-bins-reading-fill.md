# General Bins, Colors Read, and Orders That Wait Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make the number of bins, what a trader reads from the traders it follows, and when an order fills into settings of `SocialGraphMarkets`, with the present package as the case of nine bins, intentions read, and every order able to fill at any price.

**Architecture:** The package keeps its layout. `Rules.jl` loses its two tables of all 19,683 rules and reads each signal as one base-3 digit of a rule number, for any odd number of bins from 3 to 39. `Market.jl` gets one general bin function, a `reading` setting that chooses the intentions or the colors of the last step, and a `fill` setting that chooses how orders trade. Every new behavior sits behind a tag type, as the exit rules and the bin roundings do now, so the present code path stays the path of the present settings.

**Tech Stack:** Julia 1.12, `SocialGraphMarkets` (this repository), `DataFrames`, `CSV`, `JLD2`, `TOML`, `Random`, `Test`, `Documenter`.

**Spec:** `docs/superpowers/specs/2026-12-11-general-ladder-and-bins-design.md`. Read sections 3 (definitions), 4 (settings), 5 (changes), and 6 (tests). The model that the package implements now is in `docs/src/model.md`.

**Calls I made that the author can change before execution:**
- The work happens on a new branch, `general-bins-fill`, and Task 1 commits the design document and this plan on that branch.
- The module keeps one small constant, the 39 powers of 3, so that a step reads a base-3 digit without computing a power.
- An order has four fields, and no three-field form of `MyOrderModel(...)` stays. An order under the fill rule `FillAtAnyPrice()` carries the limit `Inf` (Buy) or `-Inf` (Sell).
- The fixed chance draws once for each order in a queue in each step, in a function of its own, `_drawfills!(...)`, before the orders trade.
- A saved case of the pilots, whose `settings.toml` lacks the new entries, loads with the baseline values of the new entries.

## Global Constraints

- Julia 1.12. Runs use `julia -t 10` and never more than 10 threads.
- Code style, in every `.jl` file of this plan (tests excepted):
  - Documented top-level functions only. No nested functions, closures, `do` blocks, ternary chains, or `x || throw(...)` and `&& return` one-liners.
  - Explicit `for` loops and `if` blocks. A comment on each step says what the step does.
  - Every function has a docstring with the layout of the package: signature line, description, `### Arguments`, `### Returns`, `### Example`, and `### Throws` when the function throws. Every type has `### Fields` and `### How to create one`.
- Docstring, comment, and doc prose rules: never start a sentence with a backticked name ("The `rulesignal(...)` function reads…"). Name the thing at every mention; no "the above", "as before", or "below". Define every term at its first use. No em dashes.
- Names: the entry-mix settings are the lean $h$, the conformity $J$, and the Hold preference $\mu$. The measured traits of a policy are the mean signal, the signal slope, and the Hold share. Never call a trait "lean" or "conformity".
- Symbols, as in the spec: colors run from `-K` to `K` with `K = div(colors - 1, 2)`; bins run from `-B` to `B` with `B = div(bins - 1, 2)`; `S` is the largest shown value (`1` with intentions read, `K` with colors read); `m` is the number of traders that a trader follows.
- No function assumes nine bins or a number of followed traders. A function takes the number of bins as an argument or reads `market.number_of_bins`.
- With `bins = 9`, `reading = ReadIntentions()`, and `fill = FillAtAnyPrice()`, every run gives exactly the values that it gives at commit `c329038`. The test `test/test_reference.jl` of Task 1 checks this, and it passes at the end of every task.
- The settings `bins`, `reading`, and `fill` are required fields of the builders that take them. No builder fills in a missing setting.
- The order and the number of the draws of the six random streams of the package (`attentionrng`, `newsrng`, `pricerng`, `orderrng`, `entryrng`, `turnoverrng`) do not change at nine bins. The fill stream `fillrng` is new, and only `ChanceFill(...)` draws from it.
- The package tests run with `julia --project=. --startup-file=no -e 'using Pkg; Pkg.test()'`. The study tests run with `julia -t 4 --project=studies --startup-file=no studies/test/runtests.jl`. One package test file runs with `julia --project=. --startup-file=no -e 'using SocialGraphMarkets, Test, Random; include("test/helpers.jl"); include("test/<file>.jl")'`.
- Git: work on the branch `general-bins-fill`. Every commit is local. Do not push, and do not move `main`, without the author's explicit go-ahead. Add files by name, never with `git add -A` or `git add .`: the file `docs/superpowers/specs/2026-12-09-social-graph-market-studies-design.md` has an uncommitted change that stays uncommitted. End each commit message with `Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>`.
- Never run or edit anything in the CHEME 5800 or CHEME 5660 repositories. No local path of this computer goes into a tracked file.
- No hardware or run-time number goes into the design document, the site, the README, or a docstring.

## Review Focus

- **A nine-bin run changes without any test noticing.** The reference runs of Task 1 cover four graphs, three exit rules, two bin roundings, 3, 5, and 7 colors, and a panic group. Every task ends by running `test/test_reference.jl`.
- **A step gets slow without the tables.** A step reads one signal per social trader, and the trait means are recomputed after every step in which a player leaves. `rulesignal(...)` and `ruletraits(...)` must allocate nothing (tests in Task 3), and Task 3 and Task 5 each run `test/scaling.jl` and compare with the run of Task 1: at every size the seconds per step are at most 1.5 times the seconds per step of Task 1.
- **A player and its waiting order come apart.** A player who leaves, enters, is forced to sell, or loses its order by cancellation must end the step with `market.waiting` equal to "this seat has an order in a queue". Test in Task 5 (the invariant after every step of an open market).
- **A trader who follows no one, or one trader.** With colors read, `m = 0` gives bin `0`, and `m = 1` gives the bin `round(B * color / K)`. Tests in Task 2 and Task 4.
- **A saved case of the pilots stops loading.** The pilots check each saved case against its settings before they summarize. A case folder written before this plan must load and pass `checksavedcase(...)`. Test in Task 6.

---

### Task 1: The branch and the reference runs

**Files:**
- Create: `test/reference/make_reference.jl`, `test/test_reference.jl`, and the folders `test/reference/<name>/` that the script writes
- Modify: `test/helpers.jl`, `test/runtests.jl`

**Interfaces:**
- Produces: `referencecases()::Vector` in `test/helpers.jl`. Each entry is a NamedTuple `(name, market, steps, run)`, where `market` holds the keywords of `smallmarket(...)` and `run` holds the keywords of `simulate(...)`:

| `name` | `market` | `run` |
|---|---|---|
| `"preferential-empty"` | `(kind = PreferentialSocialGraph(), seed = 1, exitrule = ExitWhenEmpty())` | `(snapshots = [400],)` |
| `"grid-turnover"` | `(kind = GridSocialGraph(), seed = 2, exitrule = RandomTurnover(0.01), rounding = RoundHalfDown(), mix = (lean = -0.2, conformity = 2.0, hold = 0.5, pricesensitive = 20 / 225))` | `(snapshots = [200, 400],)` |
| `"smallworld-panic"` | `(kind = SmallWorldSocialGraph(), seed = 3, exitrule = NoExit(), colors = 7)` | `(panicgroup = collect(1:20), panicsteps = 101:120, snapshots = [400])` |
| `"random-three-colors"` | `(kind = RandomSocialGraph(), seed = 4, exitrule = ExitWhenEmpty(), colors = 3, mix = (lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0))` | `(snapshots = [400],)` |

  Every case has `N = 1024` (the default of `smallmarket(...)`) and `steps = 400`.
- Produces: `referencerun(case)::NamedTuple`, which returns `simulate(smallmarket(; case.market...), case.steps; case.run...)`.

- [ ] **Step 1: Create the branch and commit the design and the plan**

```bash
git switch -c general-bins-fill
git add docs/superpowers/specs/2026-12-11-general-ladder-and-bins-design.md docs/superpowers/plans/2026-12-11-general-bins-reading-fill.md
git commit -m "Design and plan: general bins, colors read, and orders that wait"
```

- [ ] **Step 2: Write the failing test** in `test/test_reference.jl`, and include it last in `test/runtests.jl`

```julia
@testset "reference runs: nine bins, intentions read, any price" begin
    for case in referencecases()
        saved = loadrun(joinpath(@__DIR__, "reference", case.name))
        run = referencerun(case)
        @test isequal(run.record, saved.record)
        @test run.colorcounts == saved.colorcounts
        @test isequal(run.leavers, saved.leavers)
        @test length(run.snapshots) == length(saved.snapshots)
        for k in eachindex(run.snapshots)
            for field in (:step, :colors, :cash, :holdings, :age, :rules, :pricesensitive)
                @test getfield(run.snapshots[k], field) == getfield(saved.snapshots[k], field)
            end
        end
    end
end
```

- [ ] **Step 3: Run it and see it fail.** Expected: `ArgumentError`, the file `record.csv` does not exist.

- [ ] **Step 4: Write `referencecases()` and `referencerun(case)` in `test/helpers.jl`, and the script `test/reference/make_reference.jl`.** The script loads `test/helpers.jl`, and for each case calls `saverun(joinpath(@__DIR__, case.name), referencerun(case))`. Its header says that the script was run once, at commit `c329038`, before any change to `src/`, and that running it again replaces the reference with the values of the code at hand.

- [ ] **Step 5: Write the reference runs and record the speed of a step.**

Run: `git status --short src` (expected: no output), then `julia --project=. --startup-file=no test/reference/make_reference.jl`, then `julia --project=. --startup-file=no test/scaling.jl` and keep the printed table for Tasks 3 and 5 (in the task report, not in a tracked file).

- [ ] **Step 6: Run the package tests.** Expected: PASS, with the four reference cases.

- [ ] **Step 7: Commit** `test/reference/`, `test/test_reference.jl`, `test/helpers.jl`, `test/runtests.jl`.

### Task 2: The general bin and the third bin rounding

**Files:**
- Modify: `src/Types.jl` (`RoundHalfAwayFromZero`, the docstring of `AbstractBinRounding`), `src/Market.jl` (`neighborhoodbin`, its caller in `_updatesocial!`), `src/Simulate.jl` (the caller in `binshares`), `src/SocialGraphMarkets.jl` (exports), `studies/src/Settings.jl` (`binrounding`), `test/test_intentions.jl` (the present calls of `neighborhoodbin`), `studies/test/test_settings.jl`
- Create: `test/test_bins.jl` (included in `test/runtests.jl`)

**Interfaces:**
- Produces: `neighborhoodbin(total::Int64, largest::Int64, B::Int64, rounding::AbstractBinRounding)::Int64`, one method for each of the three roundings. `total` is the sum $c_i$, `largest` is the largest possible sum $S m_i$, and the result is `B * total / largest` rounded to a whole number from `-B` to `B`. `largest == 0` gives `0`. Throws `ArgumentError` when `largest < 0`, `abs(total) > largest`, or `B < 1`. The arithmetic uses whole numbers only (`cld` and `fld`), no floating-point division.
- Produces: `RoundHalfAwayFromZero <: AbstractBinRounding`, exported. `binrounding("away")` in `studies/src/Settings.jl` returns it.
- The three-argument methods of `neighborhoodbin` are removed. Until Task 3, the two callers pass `(total, length(followed), 4, market.rounding)`.

- [ ] **Step 1: Write the failing tests** in `test/test_bins.jl`

```julia
# the definition of spec section 3.2, with exact fractions -
function binbyfraction(total, largest, B, rounding)
    x = B * total // largest
    lower = floor(Int64, x)
    if (x - lower != 1 // 2)
        return round(Int64, x)
    elseif (rounding isa RoundHalfDown)
        return lower
    elseif (rounding isa RoundHalfTowardZero)
        return x > 0 ? lower : lower + 1
    else
        return x > 0 ? lower + 1 : lower
    end
end

@testset "the bin against its definition" begin
    for rounding in (RoundHalfTowardZero(), RoundHalfDown(), RoundHalfAwayFromZero()), S in 1:3, B in 1:7, m in 1:12
        for total in (-S * m):(S * m)
            @test neighborhoodbin(total, S * m, B, rounding) == binbyfraction(total, S * m, B, rounding)
        end
    end
end

@testset "the three cases of spec section 3.3, ties, and no followed trader" begin
    away = RoundHalfAwayFromZero()
    @test [neighborhoodbin(c, 4, 4, away) for c in -4:4] == collect(-4:4)            # S m = B: the bin is the sum
    @test [neighborhoodbin(c, 1, 2, away) for c in -1:1] == [-2, 0, 2]               # S m < B: bins -1 and 1 are never reached
    @test sort(unique([neighborhoodbin(c, 60, 2, away) for c in -60:60])) == collect(-2:2)   # S m > B: 121 sums, 5 bins
    @test neighborhoodbin(2, 8, 2, away) == 1                                         # one of four at the Buy end: the value 0.5
    @test neighborhoodbin(2, 8, 2, RoundHalfTowardZero()) == 0
    @test neighborhoodbin(-2, 8, 2, RoundHalfDown()) == -1
    @test neighborhoodbin(0, 0, 2, away) == 0
    @test_throws ArgumentError neighborhoodbin(9, 8, 2, away)
    @test_throws ArgumentError neighborhoodbin(0, -1, 2, away)
    @test_throws ArgumentError neighborhoodbin(0, 8, 0, away)
end

@testset "nine bins with intentions read: the formulas of the package before this plan" begin
    for followed in 1:16, total in (-followed):followed
        zero = total >= 0 ? cld(8 * total - followed, 2 * followed) : fld(8 * total + followed, 2 * followed)
        @test neighborhoodbin(total, followed, 4, RoundHalfTowardZero()) == zero
        @test neighborhoodbin(total, followed, 4, RoundHalfDown()) == cld(8 * total - followed, 2 * followed)
    end
end
```

Also add `@test binrounding("away") isa RoundHalfAwayFromZero` to `studies/test/test_settings.jl`.

- [ ] **Step 2: Run `test/test_bins.jl` and see it fail.** Expected: `MethodError` for the four-argument call.
- [ ] **Step 3: Implement** the three methods, the tag type, the export, and `binrounding("away")`; change the two callers and the present tests of `neighborhoodbin` in `test/test_intentions.jl` to the four-argument form with `B = 4`.
- [ ] **Step 4: Run the package tests and the study tests.** Expected: PASS, the reference runs included.
- [ ] **Step 5: Commit.**

### Task 3: The number of bins, from the rules to the market

**Files:**
- Modify: `src/Rules.jl`, `src/Types.jl` (`MyTraderPolicyModel`, `MyEntryMixModel`, `MySocialMarketModel`), `src/Factory.jl` (the three builders), `src/Market.jl` (`_enter!`, `_updatesocial!`, `_seattraits`), `src/Simulate.jl` (`binshares`, `setentrymix!`, `traderpolicy`), `src/SocialGraphMarkets.jl` (export comments), `test/helpers.jl`, every test file that calls a rule function or a builder, `test/scaling.jl`, `studies/src/Settings.jl`, `studies/test/test_settings.jl`

**Interfaces:**
- Consumes: `neighborhoodbin(total, largest, B, rounding)` from Task 2.
- Produces, in `src/Rules.jl`:
  - `const _POWERS`, the vector of `3^0` to `3^38`.
  - `_checkbins(bins::Int64)::Nothing`: throws `ArgumentError("bins must be an odd number from 3 to 39, but it is $(bins)")`.
  - `rulesignals(rule::Int64, bins::Int64)::Vector{Int64}`; `rulesignal(rule::Int64, b::Int64, bins::Int64)::Int64`; `ruletraits(rule::Int64, bins::Int64)::NamedTuple` with the fields `meansignal`, `slope`, `holdshare`, `rest`; `rulenumber(signals::Vector{Int64})::Int64`, which takes the number of bins from `length(signals)`. A rule number is valid from `0` to `3^bins - 1`. The signal slope divides by `B * (B + 1) * (2B + 1) / 3`.
  - `rulesignal(...)` and `ruletraits(...)` read the digits in a loop and allocate nothing.
  - `_NRULES`, `_RULETABLE`, `_TRAITTABLE`, and the two functions that build the tables are removed. No form of a rule function without `bins` stays.
- Produces, in the types and builders:
  - `MyTraderPolicyModel` gains `bins::Int64`; `build(MyTraderPolicyModel, (colors = 5, bins = 9, rules = Dict(...)))`; `table` has the size `colors × bins`, and column `b + B + 1` holds bin `b`.
  - `MyEntryMixModel` gains `bins::Int64`; `build(MyEntryMixModel, (colors = 5, bins = 9, lean = ..., conformity = ..., hold = ..., pricesensitive = ...))`; `chances` has the size `(colors - 2) × bins × 3`, and the exponent uses `b / B`.
  - `MySocialMarketModel` gains `number_of_bins::Int64`; `build(MySocialMarketModel, (..., colors = 5, bins = 9, ...))`. The market builder and `setentrymix!(...)` throw an `ArgumentError` whose message contains `bins` when `entrymix.bins` differs from the bins of the market.
  - `binshares(market)` returns `market.number_of_bins` shares, and entry `b + B + 1` holds bin `b`.
  - `market.rules` stays the only stored form of the base rules of a player: a step reads each signal from `market.rules` through `rulesignal(...)`.
- Produces, for the tests and the studies: `smallmarket(...)` gains the keyword `bins = 9`; `baselinesettings()` gains `bins = 9`, and `buildentrymix(...)` and `buildmarket(...)` pass `settings.bins`.

- [ ] **Step 1: Write the failing tests.** In `test/test_rules.jl`, give every present call its number of bins, `9`, and add:

```julia
@testset "rules at 3, 5, 9, and 15 bins" begin
    for bins in (3, 5, 9, 15), rule in (0, 1, div(3^bins, 2), 3^bins - 1)
        @test rulenumber(rulesignals(rule, bins)) == rule
        @test length(rulesignals(rule, bins)) == bins
    end
    @test rulesignals(0, 5) == fill(-1, 5)
    @test rulenumber(fill(0, 5)) == 121 && rulenumber(fill(1, 5)) == 242
    @test rulesignal(rulenumber([-1, 0, 1, 1, 0]), 1, 5) == 1          # entry j is bin j - 3
    traits = ruletraits(rulenumber([-1, -1, 0, 1, 1]), 5)
    @test traits.meansignal == 0.0 && traits.slope == 0.6 && traits.holdshare == 0.2 && traits.rest == 0
    @test ruletraits(19305, 9).slope == 0.3
    @test_throws ArgumentError rulesignals(243, 5)
    @test_throws ArgumentError rulesignals(0, 4)
    @test_throws ArgumentError rulesignals(0, 41)
    @test_throws ArgumentError rulenumber(zeros(Int64, 4))
    @test_throws ArgumentError rulesignal(0, 3, 5)
    rulesignal(6426, 0, 9); ruletraits(6426, 9)                         # compile before measuring
    @test (@allocated rulesignal(6426, 0, 9)) == 0
    @test (@allocated ruletraits(6426, 9)) == 0
end
```

In `test/test_policy.jl`, give every present builder call `bins = 9`, and add:

```julia
@testset "a policy and an entry mix at 5 bins" begin
    policy = build(MyTraderPolicyModel, (colors = 5, bins = 5, rules = Dict(-1 => 121, 0 => 225, 1 => 121)))
    @test size(policy.table) == (5, 5)
    @test policy(0, 1) == 1 && policy(-1, 2) == 0                       # rule 225 is [-1, -1, 0, 1, 1]; rule 121 holds
    mix = build(MyEntryMixModel, (colors = 5, bins = 5, lean = 0.3, conformity = 2.0, hold = 0.1, pricesensitive = 0.0))
    @test size(mix.chances) == (3, 5, 3)
    @test all(isapprox.(sum(mix.chances; dims = 3), 1.0))
    @test mix.chances[2, 5, 3] / mix.chances[2, 5, 1] ≈ exp(2 * (0.3 + 2.0 * 1.0))   # color 0, bin 2: b / B = 1
    @test mix.chances[2, 4, 3] / mix.chances[2, 4, 1] ≈ exp(2 * (0.3 + 2.0 * 0.5))   # color 0, bin 1: b / B = 1 / 2
    @test all(0 .<= [drawrule(Xoshiro(k), mix, 0) for k in 1:200] .< 243)
    @test_throws ArgumentError build(MyEntryMixModel, (colors = 5, bins = 4, lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0))
end
```

In `test/test_market_build.jl`, give every present builder call `bins = 9`, and add:

```julia
@testset "a market at 5 bins" begin
    market = smallmarket(N = 64, bins = 5)
    @test market.number_of_bins == 5
    @test all(0 .<= market.rules .< 243)
    SocialGraphMarkets._enter!(market, 3, 9)
    other = Xoshiro(0)
    Random.seed!(other, (UInt128(market.entryseed) << 64) + (UInt128(3) << 32) + UInt128(9))
    for _ in 1:(1 + 5 * 3 + 2); rand(other); end                         # 1 + bins ⋅ (colors - 2) + 2 draws
    @test rand(market.entryrng) == rand(other)
    record = simulate(market, 50).record
    @test size(record, 1) == 50
    shares = binshares(market)
    @test length(shares) == 5 && sum(shares) ≈ 1.0
    nine = build(MyEntryMixModel, (colors = 5, bins = 9, lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0))
    @test occursin("bins", errormessage(() -> setentrymix!(market, nine)))
    @test traderpolicy(market, 1).bins == 5
end
```

- [ ] **Step 2: Run the three test files and see them fail.** Expected: `MethodError` for `rulesignals(rule, bins)`.
- [ ] **Step 3: Implement,** in this order: `Rules.jl`; the policy and the entry mix (types and builders); the market (type, builder, `_enter!`, `_updatesocial!`, `_seattraits`, `binshares`, `setentrymix!`, `traderpolicy`); the helper and the remaining test files; `test/scaling.jl`; the three functions of `studies/src/Settings.jl`. In `_updatesocial!` the bin is `neighborhoodbin(total, length(followed), B, market.rounding)` with `B = div(market.number_of_bins - 1, 2)`.
- [ ] **Step 4: Run the package tests and the study tests.** Expected: PASS, the reference runs included.
- [ ] **Step 5: Run `julia --project=. --startup-file=no test/scaling.jl`** and compare with the table of Task 1. Expected: at every size, at most 1.5 times the seconds per step of Task 1. Report both tables.
- [ ] **Step 6: Commit.**

### Task 4: Colors read

**Files:**
- Modify: `src/Types.jl` (`AbstractReading`, `ReadIntentions`, `ReadColors`, the market), `src/Factory.jl` (market builder), `src/Market.jl` (`_enter!`, `_updatesocial!`, `step!`), `src/Simulate.jl` (`binshares`), `src/SocialGraphMarkets.jl` (exports), `test/helpers.jl`, the test files that call the market builder, `test/scaling.jl`, `studies/src/Settings.jl`, `studies/test/test_settings.jl`
- Create: `test/test_reading.jl` (included in `test/runtests.jl`)

**Interfaces:**
- Produces: `abstract type AbstractReading`, with the tags `ReadIntentions` and `ReadColors`, exported.
- Produces: the market fields `reading::AbstractReading` and `lastcolors::Vector{Int64}`, and the required builder setting `reading`.
- `market.lastcolors[i]` is the value that the followers of seat `i` read in the next step when colors are read: the color of a social player, `K * intention` of a price-sensitive player, and `0` at the seat of a player who entered at the end of the step. The function `step!(...)` sets every entry where it sets `market.lastorders`, and `_enter!(...)` sets the entry of its seat to `0`. The entries are kept under both readings.
- With `ReadColors()`, the sum of a social trader adds `market.lastcolors` of the followed traders that the trader looks at, and the bin is `neighborhoodbin(total, K * length(followed), B, market.rounding)`. With `ReadIntentions()`, the sum and the bin are those of Task 3. The attention draws and the news draw do not change. `binshares(market)` follows the same reading.
- Produces, for the tests and the studies: `smallmarket(...)` gains the keywords `reading = ReadIntentions()` and `news = 0.01`; `baselinesettings()` gains `reading = "intention"`; `readingrule(name::String)::AbstractReading` in `studies/src/Settings.jl` returns `ReadIntentions()` for `"intention"` and `ReadColors()` for `"color"`, and throws an `ArgumentError` for every other name; `buildmarket(...)` passes `readingrule(settings.reading)`.

- [ ] **Step 1: Write the failing tests** in `test/test_reading.jl`

```julia
# nine seats by hand, every attention weight 1.0, no news, 5 colors and 5 bins -
function handmarket(rounding)
    graph = MySocialGraphModel()
    graph.kind = RandomSocialGraph()
    graph.followed = [[2, 3, 4, 5], Int64[], Int64[], Int64[], Int64[], [7], Int64[], [9], Int64[]]
    graph.attention = [fill(1.0, length(f)) for f in graph.followed]
    dealer = build(MyDealerModel, (price = 100.0, depth = 5.0, number_of_traders = 9, limit_per_trader = 10 / 225))
    mix = build(MyEntryMixModel, (colors = 5, bins = 5, lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0))
    market = build(MySocialMarketModel, (graph = graph, dealer = dealer, entrymix = mix, colors = 5, bins = 5, news = 0.0,
        patience = 5, activity = 0.1, windows = (10.0, 40.0), bands = (1.0, 2.0), cash = 1000.0, holdings = 10,
        exitrule = NoExit(), rounding = rounding, reading = ReadColors(), seed = 1))
    market.rules .= rulenumber([-1, -1, 0, 1, 1])      # every seat, every middle color: follow the bin
    market.colors .= 0
    return market
end

@testset "one step with colors read, by hand" begin
    for (rounding, expected) in ((RoundHalfAwayFromZero(), 1), (RoundHalfTowardZero(), 0))
        market = handmarket(rounding)
        market.lastcolors = [0, 2, 0, 0, 0, 0, 2, 0, 0]    # seat 2 at the Buy end; seat 7 shows 2; seat 9 shows 0
        orders = fill(0, 9)
        SocialGraphMarkets._updatesocial!(market, orders, nothing)
        @test market.colors[1] == expected     # the sum 2 of at most 8: the value 0.5, bin 1 away from 0, bin 0 toward 0
        @test market.colors[6] == 1            # the sum 2 of at most 2: bin 2, Buy signal
        @test market.colors[8] == 0            # the followed seat shows 0: bin 0, Hold signal
        @test market.colors[2] == 0            # a trader who follows no one has bin 0
    end
end

@testset "the shown colors after a step" begin
    market = smallmarket(N = 256, bins = 5, reading = ReadColors(), rounding = RoundHalfAwayFromZero(), exitrule = RandomTurnover(0.05))
    K = 2
    for t in 1:40
        step!(market, t)
        for i in 1:256
            if (market.born[i] == t)
                @test market.lastcolors[i] == 0
            elseif (market.pricesensitive[i] == true)
                @test market.lastcolors[i] == K * market.lastorders[i]
            else
                @test market.lastcolors[i] == market.colors[i]
            end
        end
    end
    @test length(binshares(market)) == 5 && sum(binshares(market)) ≈ 1.0
end

@testset "intentions read is the market of Task 3" begin
    a = simulate(smallmarket(N = 256, seed = 5), 100).record
    b = simulate(smallmarket(N = 256, seed = 5, reading = ReadIntentions()), 100).record
    @test isequal(a, b)
end
```

Add to `studies/test/test_settings.jl`: `@test readingrule("color") isa ReadColors`, `@test readingrule("intention") isa ReadIntentions`, and `@test_throws ArgumentError readingrule("colour")`.

- [ ] **Step 2: Run `test/test_reading.jl` and see it fail.** Expected: `UndefVarError` for `ReadColors`.
- [ ] **Step 3: Implement,** and give every present call of the market builder in the tests and in `test/scaling.jl` the setting `reading = ReadIntentions()`.
- [ ] **Step 4: Run the package tests and the study tests.** Expected: PASS, the reference runs included.
- [ ] **Step 5: Commit.**

### Task 5: Orders that wait

**Files:**
- Modify: `src/Types.jl` (`MyOrderModel`, `AbstractFillRule` and its three members, the market), `src/Factory.jl` (market builder), `src/Market.jl` (`_enter!`, `_updatesocial!`, `_placeorders!`, `_cancelorders!`, `_matchorders!`, `_dealerfill!`, `step!`, and the new `_drawfills!` and `_cantrade`), `src/SocialGraphMarkets.jl` (exports), `test/helpers.jl`, `test/test_orders.jl` and `test/test_step.jl` (the calls of `MyOrderModel(...)`), the test files that call the market builder, `test/scaling.jl`, `studies/src/Settings.jl`, `studies/test/test_settings.jl`
- Create: `test/test_fill.jl` (included in `test/runtests.jl` before `test_reference.jl`)

**Interfaces:**
- Produces: `abstract type AbstractFillRule`; `struct FillAtAnyPrice`; `struct LimitPriceFill` with the field `tolerance::Float64`; `struct ChanceFill` with the field `chance::Float64`; all exported. The market builder throws an `ArgumentError` for a tolerance that is negative or `NaN` (`Inf` is allowed) and for a chance outside `0` to `1`.
- Produces: `MyOrderModel(trader::Int64, side::Int64, step::Int64, limit::Float64)`.
- Produces: the market fields `fill::AbstractFillRule`, `waiting::Vector{Bool}` (seat `i` has an order in a queue), `mayfill::Vector{Bool}` (the draw of this step for the order of seat `i`), and `fillrng::Xoshiro`, and the required builder setting `fill`. The builder takes the seed of `fillrng` as a seventh `rand(master, UInt64)`, after the seed of `turnoverrng`.
- The signatures of `_placeorders!`, `_cancelorders!`, `_matchorders!`, `_dealerfill!`, and `step!`, and the fields that each returns, do not change.
- Produces: `_drawfills!(market::MySocialMarketModel)::Nothing`, called by `step!(...)` after `_cancelorders!` and before `_matchorders!`. Under `ChanceFill(chance)` it takes one `rand(market.fillrng)` for each order of the buy queue, front first, and then for each order of the sell queue, and sets `market.mayfill[order.trader]` to `draw < chance`. Under the other two fill rules it draws nothing.
- Produces: `_cantrade(rule::AbstractFillRule, market::MySocialMarketModel, order::MyOrderModel, price::Float64)::Bool`, one method for each fill rule: always `true` for `FillAtAnyPrice`; `order.limit >= price` for a Buy order and `order.limit <= price` for a Sell order under `LimitPriceFill`; `market.mayfill[order.trader]` under `ChanceFill`.
- Behavior under `FillAtAnyPrice()`: the statements of the package at commit `c329038`. An order carries the limit `Inf` (Buy) or `-Inf` (Sell), `market.waiting` stays `false` at every seat, and a player can hold several orders.
- Behavior under `LimitPriceFill(δ)` and `ChanceFill(φ)`, from spec section 3.8:
  - `_placeorders!`: a seat with `market.waiting[i] == true` places no order and is not counted as rejected. A new order sets `market.waiting[i] = true`. With the dealer's price `P` before the fills of the step, the limit is `P * (1 + δ)` for a Buy order and `P * (1 - δ)` for a Sell order under `LimitPriceFill(δ)`, and `Inf` or `-Inf` under `ChanceFill(φ)`.
  - `_updatesocial!`: a social seat with `market.waiting[i] == true` keeps its color and its intention, and still takes its attention draws and its news draw. A social seat at `K` or `-K` with `market.waiting[i] == false` returns to `0`, and news can then move it. A seat of the panic group moves to `-K`; when that seat has a Buy order in the buy queue, `step!(...)` removes the order before the new orders are placed, counts it as canceled, and sets `market.waiting[i] = false`.
  - `_matchorders!`: with the dealer's price `P`, the Buy orders and the Sell orders with `_cantrade(...) == true` pair off in their order of arrival and trade at `P`. An order that cannot trade keeps its place in its queue. An order whose trader can no longer back it is removed and counted as rejected.
  - `_dealerfill!`: the dealer goes through the buy queue and then the sell queue, front first. For each order with `_cantrade(...) == true` at the dealer's fill price of that moment (`W / (Q - 1)` for a Buy order, `W / (Q + 1)` for a Sell order), the dealer fills the order; every other order keeps its place. The dealer stops at `market.dealer.limit` fills, and stops for the step when it holds fewer than `2` shares, as now.
  - Every order that leaves a queue (filled, rejected, canceled by `_cancelorders!`, or dropped because its player leaves) sets `market.waiting[order.trader] = false`. `_enter!(...)` sets `market.waiting[i] = false` and `market.mayfill[i] = false`.
- Produces, for the tests and the studies: `smallmarket(...)` gains the keyword `fill = FillAtAnyPrice()`; `baselinesettings()` gains `fill = "any"`, `tolerance = 0.0`, and `fillchance = 1.0`; `fillrule(name::String, tolerance::Float64, chance::Float64)::AbstractFillRule` in `studies/src/Settings.jl` returns `FillAtAnyPrice()` for `"any"`, `LimitPriceFill(tolerance)` for `"limit"`, and `ChanceFill(chance)` for `"chance"`, and throws an `ArgumentError` for every other name; `buildmarket(...)` passes `fillrule(settings.fill, settings.tolerance, settings.fillchance)`.

- [ ] **Step 1: Write the failing tests** in `test/test_fill.jl`. Each test builds its market with `quiet(fill)`:

```julia
# 64 social seats that never move by themselves: no news, and every rule holds at every bin -
function quiet(fill; patience = 5)
    market = smallmarket(N = 64, kind = GridSocialGraph(), bins = 5, reading = ReadColors(), rounding = RoundHalfAwayFromZero(),
        news = 0.0, fill = fill, mix = (lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0))
    market.rules .= 121                                   # Hold at each of the 5 bins
    market.patience = patience
    return market
end
sellsnext!(market, i) = (market.rules[i, :] .= 0; market.colors[i] = -1)   # rule 0 sells at every bin: seat i reaches -2 in the next step
```

The tests, each as its own `@testset`:

| Test | Setup | Assertions |
|---|---|---|
| limit prices | `quiet(LimitPriceFill(0.01))`; `orders[1] = 1`, `orders[2] = -1`; `_placeorders!(market, orders, 1)` twice (steps 1 and 2) | first call: `buys == 1`, `sells == 1`, `peek(market.buyqueue).limit ≈ 101.0`, `peek(market.sellqueue).limit ≈ 99.0`, `market.waiting[1] && market.waiting[2]`; second call: `buys == 0`, `sells == 0`, `rejected == 0`, both queues of length 1 |
| a Sell order outside its limit waits | `quiet(LimitPriceFill(0.0))`; `sellsnext!(market, 2)`; `step!` for `t = 1, 2, 3` | after each step: `market.colors[2] == -2`, `market.lastcolors[2] == -2`, `market.lastorders[2] == -1`, `length(market.sellqueue) == 1`, `market.waiting[2]`, `market.holdings[2] == 10`, `dealerprice(market.dealer) == 100.0`; the step results have `sells == 1` at step 1 and `sells == 0` at steps 2 and 3 |
| canceled after `patience` steps | the same market, `step!` for `t = 1:7` | after step 6: `market.waiting[2] == false`, `length(market.sellqueue) == 0`, and the result of step 6 has `canceled == 1`; after step 7: `market.colors[2] == 0` |
| filled, then back to `0` | `quiet(LimitPriceFill(0.01))`; `sellsnext!(market, 2)`; `step!` for `t = 1, 2` | after step 1: `market.holdings[2] == 9`, `market.waiting[2] == false`, `market.colors[2] == -2`; after step 2: `market.colors[2] == 0` |
| fills when the price comes back | `quiet(LimitPriceFill(0.0); patience = 50)`; `sellsnext!(market, 2)`; `step!(market, 1)`; then `market.dealer.cash = 101.0 * market.dealer.shares`; `step!(market, 2)`; `step!(market, 3)` | after step 2: `market.holdings[2] == 9` and `market.waiting[2] == false`; after step 3: `market.colors[2] == 0` |
| cannot back the order | `quiet(LimitPriceFill(0.01))`; `sellsnext!(market, 2)`; `market.holdings[2] = 0`; `step!` for `t = 1, 2` | step 1: `sells == 0`, `rejected == 1`, `market.waiting[2] == false`, `market.colors[2] == -2`; after step 2: `market.colors[2] == 0` |
| an order passed over keeps its place | `quiet(LimitPriceFill(0.01))`; push `MyOrderModel(2, -1, 1, 101.0)` and then `MyOrderModel(3, -1, 1, 99.0)` onto the sell queue and `MyOrderModel(4, 1, 1, 101.0)` onto the buy queue; set `market.waiting[2:4] .= true`; `_matchorders!(market)` | `matched == 1`, `market.holdings[3] == 9`, `market.holdings[4] == 11`, `market.holdings[2] == 10`, `length(market.sellqueue) == 1`, `peek(market.sellqueue).trader == 2`, `findall(market.waiting) == [2]` |
| tolerance `0`: the dealer fills nothing | `smallmarket(N = 256, bins = 5, reading = ReadColors(), fill = LimitPriceFill(0.0))`; `simulate(market, 100)` | `all(record.filled .== 0)`, `all(record.price .== 100.0)` |
| chance `1` is the limit price with tolerance `Inf` | two markets `smallmarket(N = 256, seed = 7, bins = 5, reading = ReadColors(), fill = ...)` with `ChanceFill(1.0)` and `LimitPriceFill(Inf)`; `simulate(..., 200)` | the two records are `isequal`, and the two `market.colors` are equal |
| chance `0`: nothing fills | `smallmarket(N = 256, bins = 5, reading = ReadColors(), fill = ChanceFill(0.0))`; `simulate(market, 60)` | `sum(record.matched) == 0`, `sum(record.filled) == 0`, `sum(record.canceled) > 0` |
| one draw for each order | `quiet(ChanceFill(0.5))`; three Buy orders and two Sell orders pushed by hand; `other = copy(market.fillrng)`; `SocialGraphMarkets._drawfills!(market)` | after five `rand(other)` calls, `rand(market.fillrng) == rand(other)`; under `quiet(LimitPriceFill(0.01))` with the same orders, `rand(market.fillrng) == rand(other)` with no call between |
| a forced seller loses its Buy order | `quiet(LimitPriceFill(0.0))`; `market.rules[2, :] .= 242; market.colors[2] = 1`; `step!(market, 1)` (seat 2 at `2`, a Buy order waits); `panic = falses(64); panic[2] = true; step!(market, 2; panic = panic)` | after step 2: `length(market.buyqueue) == 0`, `market.colors[2] == -2`, `length(market.sellqueue) == 1`, `peek(market.sellqueue).trader == 2`, `market.waiting[2]` |
| a player and its order stay together | `smallmarket(N = 1024, bins = 5, reading = ReadColors(), rounding = RoundHalfAwayFromZero(), exitrule = ExitWhenEmpty(), fill = LimitPriceFill(0.002), mix = (lean = 0.0, conformity = 2.0, hold = 0.0, pricesensitive = 20 / 225))`; `step!` for `t = 1:300` | after every step: the seats of the orders in the two queues are all different, and `market.waiting[i]` is `true` exactly at those seats |
| rejected settings | `smallmarket(N = 64, fill = ...)` | `ArgumentError` for `LimitPriceFill(-0.1)`, `LimitPriceFill(NaN)`, `ChanceFill(1.5)`, and `ChanceFill(-0.1)` |
| any price is the market of Task 4 | `smallmarket(N = 256, seed = 5)` and `smallmarket(N = 256, seed = 5, fill = FillAtAnyPrice())`; `simulate(..., 100)` | the two records are `isequal` |

Add to `studies/test/test_settings.jl`: `@test fillrule("limit", 0.002, 1.0) == LimitPriceFill(0.002)`, `@test fillrule("chance", 0.0, 0.4) == ChanceFill(0.4)`, `@test fillrule("any", 0.0, 1.0) isa FillAtAnyPrice`, and `@test_throws ArgumentError fillrule("market", 0.0, 1.0)`.

- [ ] **Step 2: Run `test/test_fill.jl` and see it fail.** Expected: `UndefVarError` for `LimitPriceFill`.
- [ ] **Step 3: Implement,** in this order: the types and the builder; `MyOrderModel` with its limit, and the present calls in `test/test_orders.jl` and `test/test_step.jl` (limit `Inf` for a Buy order, `-Inf` for a Sell order); `_placeorders!` and `_cancelorders!`; `_drawfills!` and `_cantrade`; `_matchorders!` and `_dealerfill!`; `_updatesocial!`, `_enter!`, and `step!`; the helper, the remaining builder calls, `test/scaling.jl`, and the studies settings.
- [ ] **Step 4: Run the package tests and the study tests.** Expected: PASS, the reference runs included.
- [ ] **Step 5: Run `julia --project=. --startup-file=no test/scaling.jl`** and compare with the table of Task 1, with the criterion of Task 3. Report both tables.
- [ ] **Step 6: Commit.**

### Task 6: The study code: the table of bin shares and the saved cases

**Files:**
- Modify: `studies/src/Runs.jl` (`runcase`, `loadcase`, and the new `bincolumns`), `studies/Include.jl` header if it lists functions, `studies/test/test_runs.jl`

**Interfaces:**
- Consumes: the settings `bins`, `reading`, `fill`, `tolerance`, and `fillchance` of `baselinesettings()` from Tasks 3 to 5.
- Produces: `bincolumns(bins::Int64)::Vector{Symbol}`: `sell<k>` for `k` from `B` down to `1`, then `zero`, then `buy<k>` for `k` from `1` to `B`. `bincolumns(9)` is `[:sell4, :sell3, :sell2, :sell1, :zero, :buy1, :buy2, :buy3, :buy4]`.
- The table `bins` of `runcase(...)` has the columns `step`, `bincolumns(settings.bins)...`, and `nonzero`, one minus the share at bin `0`.
- `loadcase(folder)` adds to the saved settings each of the five entries `bins`, `reading`, `fill`, `tolerance`, and `fillchance` that the file `settings.toml` lacks, with its value in `baselinesettings()`, and reads `bins.csv` with the columns of the saved number of bins.

- [ ] **Step 1: Write the failing tests** in `studies/test/test_runs.jl`

```julia
@testset "the table of bin shares at 5 and 9 bins" begin
    @test bincolumns(9) == [:sell4, :sell3, :sell2, :sell1, :zero, :buy1, :buy2, :buy3, :buy4]
    @test bincolumns(5) == [:sell2, :sell1, :zero, :buy1, :buy2]
    settings = merge(baselinesettings(), (side = 16, bins = 5, reading = "color", rounding = "away", fill = "limit", tolerance = 0.002))
    result = runcase(settings, [(steps = 120,)]; binevery = 50)
    @test propertynames(result.bins) == [:step, :sell2, :sell1, :zero, :buy1, :buy2, :nonzero]
    @test all(isapprox.(result.bins.nonzero, 1.0 .- result.bins.zero))
end

@testset "a case saved before the new settings still loads" begin
    settings = merge(baselinesettings(), (side = 16,))
    case = (name = "old", settings = settings, phases = [(steps = 120,)], snapshots = Int64[])
    folder = mktempdir()
    savecase(joinpath(folder, "old"), case, runcase(settings, case.phases; binevery = 50), "test")
    path = joinpath(folder, "old", "settings.toml")
    document = TOML.parsefile(path)
    for key in ("bins", "reading", "fill", "tolerance", "fillchance")
        delete!(document["settings"], key)                 # the file as the pilots of 2026-12-10 wrote it
    end
    f = open(path, "w"); TOML.print(f, document); close(f)
    loaded = loadcase(joinpath(folder, "old"))
    @test loaded.settings["bins"] == 9 && loaded.settings["reading"] == "intention" && loaded.settings["fill"] == "any"
    checksavedcase(loaded, case)                           # throws when the saved settings differ from the case
    @test propertynames(loaded.bins)[2] == :sell4
end
```

- [ ] **Step 2: Run the study tests and see the two test sets fail.** Expected: `UndefVarError` for `bincolumns`.
- [ ] **Step 3: Implement** `bincolumns`, and change `runcase` and `loadcase`.
- [ ] **Step 4: Run the study tests.** Expected: PASS.
- [ ] **Step 5: Commit.**

### Task 7: The documentation

**Files:**
- Modify: `README.md`, `docs/src/model.md`, `docs/src/quickstart.md`, `docs/src/library.md`, `docs/src/internals.md`, `docs/src/index.md` where it states nine bins, and every docstring in `src/` and `studies/src/` that states nine bins, bins `-4` to `4`, 19,683 rules, "hidden color", or the three-field order

**Interfaces:**
- Consumes: every name of Tasks 2 to 6.

- [ ] **Step 1: Find the stale statements.**

Run: `grep -rnE "nine|19,683|19683|\b-4\b|3\^9|hidden|b \+ 5|b / 4" README.md docs/src src studies/src`
Each hit is rewritten for general `K` and `B`, or stated as the L16a case of nine bins with intentions read.

- [ ] **Step 2: Rewrite the model page** `docs/src/model.md` from spec section 3: the shown value and the largest shown value $S$ (3.1), the sum and the bin (3.2), sums that share a bin (3.3), ties and the three roundings (3.4), rules and policies (3.5), traits and the entry mix (3.6), the table of cases (3.7), and orders that wait with the three fill rules (3.8). The page states that the L16a lecture uses nine bins with intentions read and every order able to fill at any price.

- [ ] **Step 3: Update the quick start** in `README.md` and `docs/src/quickstart.md` so that each builder call holds `bins = 9`, `reading = ReadIntentions()`, and `fill = FillAtAnyPrice()`, and add the new exported names to `docs/src/library.md` and the new private functions to `docs/src/internals.md`.

- [ ] **Step 4: Run the quick start and build the site.**

Run the lines of the README quick start in `julia --project=. --startup-file=no`, then `julia --project=docs --startup-file=no -e 'using Pkg; Pkg.instantiate(); include("docs/make.jl")'`.
Expected: the quick start runs, and the build ends with no error and no warning about a missing docstring. The built site stays on this computer.

- [ ] **Step 5: Scan the prose.**

Run: `grep -rnE '(^|[.:] )`' README.md docs/src` and `grep -rn "—" README.md docs/src src studies/src`
Expected: no sentence that starts with a backticked name, and no em dash.

- [ ] **Step 6: Run the package tests and the study tests one last time.** Expected: PASS.
- [ ] **Step 7: Commit.**
