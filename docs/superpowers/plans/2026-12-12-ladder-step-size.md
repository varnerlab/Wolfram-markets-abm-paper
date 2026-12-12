# The Largest Step on the Ladder Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add the setting `maxstep`, the largest step $D$, so that a signal of a base rule is a whole number of colors from $-D$ to $D$, with every run at `maxstep = 1` equal to the run of the package now.

**Architecture:** A rule number becomes a number in base $2D + 1$, and the rule functions, the policy, the entry mix, and the market each take the largest step. The market stores the powers of $2D + 1$ once, so that a step reads one digit of a rule number without allocating. The study code passes the setting through, and the pages and docstrings are restated for a general largest step.

**Tech Stack:** Julia 1.12, the package `SocialGraphMarkets` (`src/`), its tests (`test/`), the study code (`studies/`), Documenter (`docs/`).

**Spec:** `docs/superpowers/specs/2026-12-12-ladder-step-size-design.md`, which adds to `docs/superpowers/specs/2026-12-11-general-ladder-and-bins-design.md`.

## Global Constraints

- Julia 1.12. Runs use `julia -t 10` and never more than 10 threads.
- Code style, in every `.jl` file of this plan (tests excepted):
  - Documented top-level functions only. No nested functions, closures, `do` blocks, ternary chains, or `x || throw(...)` and `&& return` one-liners.
  - Explicit `for` loops and `if` blocks. A comment on each step says what the step does.
  - Every function has a docstring with the layout of the package: signature line, description, `### Arguments`, `### Returns`, `### Example`, and `### Throws` when the function throws. Every type has `### Fields` and `### How to create one`.
- Docstring, comment, and doc prose rules: never start a sentence with a backticked name. Name the thing at every mention; no "the above", "as before", or "below". Define every term at its first use. No em dashes.
- Names: the entry-mix settings are the lean $h$, the conformity $J$, and the Hold preference $\mu$. The measured traits of a policy are the mean signal, the signal slope, and the Hold share. Never call a trait "lean" or "conformity".
- Symbols, as in the two specs: colors run from `-K` to `K` with `K = div(colors - 1, 2)`; bins run from `-B` to `B` with `B = div(bins - 1, 2)`; `D` is the largest step, the setting `maxstep`; `S` is the largest shown value; `m` is the number of traders that a trader follows.
- No function assumes `maxstep = 1`, nine bins, or a number of followed traders. No function has a default largest step. The setting `maxstep` is a required field of the builders that take it, and no builder fills in a missing setting.
- With `maxstep = 1`, every run gives exactly the values that it gives at commit `e67984d`. The test `test/test_reference.jl` checks this against the files under `test/reference/`, which no task changes, and it passes at the end of Task 1 and of every later task.
- The order and the number of the draws of the seven random streams of the package do not change. The entry of a new player uses `1 + bins * (colors - 2) + 2` random numbers for every largest step.
- A step with `maxstep = 1` takes at most 1.1 times as long as a step at commit `e67984d`, by the table that `julia --project=. --startup-file=no test/scaling.jl` prints.
- The package tests run with `julia --project=. --startup-file=no -e 'using Pkg; Pkg.test()'`. The study tests run with `julia -t 4 --project=studies --startup-file=no studies/test/runtests.jl`. One package test file runs with `julia --project=. --startup-file=no -e 'using SocialGraphMarkets, Test, Random; include("test/helpers.jl"); include("test/<file>.jl")'`.
- Git: work on the branch `ladder-step-size`, created from `main`. Every commit is local. Do not push, and do not move `main`, without the author's explicit go-ahead. Add files by name, never with `git add -A` or `git add .`: the file `docs/superpowers/specs/2026-12-09-social-graph-market-studies-design.md` has an uncommitted change that stays uncommitted. End each commit message with `Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>`.
- Never run or edit anything in the CHEME 5800 or CHEME 5660 repositories. No local path of this computer goes into a tracked file.
- No hardware or run-time number goes into a design document, the site, the README, or a docstring.

## Review Focus

- A signal that would carry a trader past an end of the ladder: the trader stops at that end and intends to buy or to sell in that step. Test in Task 1.
- A rule number near the limit of a 64-bit whole number: 27 bins with `maxstep = 2` works, and 29 bins with `maxstep = 2` is rejected with an `ArgumentError`, not an overflow. Test in Task 1.
- A rule number that is valid at a larger largest step, written by hand into `market.rules` of a market with a smaller largest step: the step throws an `ArgumentError` and never reads a wrong signal. Test in Task 1.
- An entry mix with another largest step than the market, passed to the market builder or to `setentrymix!(...)`: an `ArgumentError`. Test in Task 1.
- A study case saved before this change, whose settings file has no `maxstep`: the case loads with `maxstep = 1`. Test in Task 2.

---

### Task 1: The largest step in the package

**Files:**
- Modify: `src/Rules.jl`, `src/Types.jl`, `src/Factory.jl`, `src/Market.jl`, `src/Simulate.jl`, `src/SocialGraphMarkets.jl`
- Modify: `test/helpers.jl`, `test/scaling.jl`, `test/reference/make_reference.jl`, and every file under `test/` that calls a rule function or a builder
- Test: `test/test_rules.jl`, `test/test_policy.jl`, `test/test_market_build.jl`, `test/test_intentions.jl`, `test/test_simulate.jl`, `test/test_fill.jl`

**Interfaces:**
- Consumes: the package at commit `e67984d`.
- Produces:
  - `_checkbins(bins::Int64, maxstep::Int64)::Nothing` throws an `ArgumentError` when `maxstep < 1`, when `bins` is even or less than `3`, or when `(2 * maxstep + 1)^bins` does not fit in an `Int64`. It replaces `_checkbins(bins)`.
  - `_rulepowers(bins::Int64, maxstep::Int64)::Vector{Int64}` returns `bins + 1` entries, entry `j` equal to `(2 * maxstep + 1)^(j - 1)`, so that its last entry is the number of base rules. It replaces `_powersofthree()` and `_POWERS`.
  - `rulesignals(rule::Int64, bins::Int64, maxstep::Int64)::Vector{Int64}`, `rulenumber(signals::Vector{Int64}, maxstep::Int64)::Int64`, `rulesignal(rule::Int64, b::Int64, bins::Int64, maxstep::Int64)::Int64`, and `ruletraits(rule::Int64, bins::Int64, maxstep::Int64)::NamedTuple`. The functions `rulesignal(...)` and `ruletraits(...)` still do not allocate.
  - `_rulesignal(rule::Int64, b::Int64, powers::Vector{Int64}, maxstep::Int64)::Int64`, private: checks `0 <= rule < powers[end]`, throws an `ArgumentError` otherwise, and reads the digit at bin `b`. The step calls it with `market.powers`.
  - `MyTraderPolicyModel` and `MyEntryMixModel` each gain the field `maxstep::Int64`, and their builders require `maxstep` in `data`. The field `chances` of the entry mix has the size `(colors - 2, bins, 2 * maxstep + 1)`, with the signal `a` at index `a + maxstep + 1`.
  - `MySocialMarketModel` gains the fields `maxstep::Int64` and `powers::Vector{Int64}`, and its builder requires `maxstep` in `data`.
  - `smallmarket(...)` of `test/helpers.jl` gains the keyword `maxstep = 1`.

- [ ] **Step 1: The branch, and the step time now**

Run `git checkout -b ladder-step-size main`, then commit the two files `docs/superpowers/specs/2026-12-12-ladder-step-size-design.md` and `docs/superpowers/plans/2026-12-12-ladder-step-size.md`. Run `julia --project=. --startup-file=no test/scaling.jl` and keep the printed table in the task report.

- [ ] **Step 2: Write the failing tests of the rule functions** (`test/test_rules.jl`)

Give every existing call of a rule function in `test/` the largest step `1` as its last argument. Then add:

```julia
@testset "rule numbers with a largest step" begin
    @test rulesignals(2930, 5, 2) == [-2, -1, 0, 1, 2]
    @test rulenumber([-2, -1, 0, 1, 2], 2) == 2930
    @test rulenumber(fill(-2, 5), 2) == 0 && rulenumber(fill(0, 5), 2) == 1562 && rulenumber(fill(2, 5), 2) == 3124
    @test rulesignal(2930, 2, 5, 2) == 2 && rulesignal(2930, -1, 5, 2) == -1
    @test rulesignals(6426, 9, 1) == [-1, -1, -1, 0, 0, 1, 1, 1, -1]            # the largest step 1 is the package before
    for (maxstep, bins) in ((2, 3), (2, 27), (3, 3), (3, 21))
        last = (2 * maxstep + 1)^bins - 1
        @test rulesignals(last, bins, maxstep) == fill(maxstep, bins) && rulenumber(fill(maxstep, bins), maxstep) == last
        @test rulesignals(0, bins, maxstep) == fill(-maxstep, bins)
        @test_throws ArgumentError rulesignals(last + 1, bins, maxstep)
    end
    @test rulenumber(fill(2, 27), 2) == 7450580596923828124
    @test_throws ArgumentError rulesignals(0, 29, 2)                            # 5^29 does not fit in an Int64
    @test_throws ArgumentError rulesignals(0, 41, 1)
    @test_throws ArgumentError rulesignals(0, 5, 0)
    @test_throws ArgumentError rulesignal(2930, 0, 5, 1)                        # rule 2930 needs the largest step 2
    @test_throws ArgumentError rulenumber([-2, 0, 3, 0, 0], 2)                  # a signal outside -2 to 2
    t = ruletraits(2930, 5, 2)
    @test t.meansignal == 0.0 && t.slope == 1.0 && t.holdshare == 0.2 && t.rest == 0
    @test ruletraits(3124, 5, 2).meansignal == 2.0 && ruletraits(1562, 5, 2).holdshare == 1.0
end
```

Extend the existing allocation test to `maxstep = 2`: `(@allocated rulesignal(2930, 2, 5, 2)) == 0` and `(@allocated ruletraits(2930, 5, 2)) == 0`, measured inside a function as the existing test does.

- [ ] **Step 3: Run the tests and see them fail**

Run the file `test_rules.jl` as the Global Constraints say. Expected: a `MethodError` for the four-argument calls.

- [ ] **Step 4: Change the rule functions** (`src/Rules.jl`)

Write the signatures of the Interfaces block. A digit of a rule number is `a + maxstep`, in base `2 * maxstep + 1`. The traits keep their formulas and are not divided by the largest step.

- [ ] **Step 5: Write the failing tests of the policy and the entry mix** (`test/test_policy.jl`)

```julia
@testset "a policy and an entry mix with the largest step 2" begin
    policy = build(MyTraderPolicyModel, (colors = 5, bins = 5, maxstep = 2, rules = Dict(-1 => 2930, 0 => 2930, 1 => 2930)))
    @test policy.maxstep == 2 && policy(0, 2) == 2 && policy(1, -2) == -2
    @test policy.table[3, :] == [-2, -1, 0, 1, 2]     # color 0 moves by the signal
    @test policy.table[4, :] == [-1, 0, 1, 2, 2]      # color 1 with the signal 2 stops at the Buy end
    @test policy.table[2, :] == [-2, -2, -1, 0, 1]    # color -1 with the signal -2 stops at the Sell end
    @test policy.table[1, :] == fill(0, 5) && policy.table[5, :] == fill(0, 5)
    @test build(MyTraderPolicyModel, (colors = 5, bins = 5, maxstep = 3, rules = Dict(-1 => 0, 0 => 0, 1 => 0))).maxstep == 3
    @test_throws ArgumentError build(MyTraderPolicyModel, (colors = 5, bins = 5, maxstep = 4, rules = Dict(-1 => 0, 0 => 0, 1 => 0)))   # above 2K - 1
    @test_throws ArgumentError build(MyTraderPolicyModel, (colors = 5, bins = 5, maxstep = 0, rules = Dict(-1 => 0, 0 => 0, 1 => 0)))
    @test_throws ArgumentError build(MyTraderPolicyModel, (colors = 3, bins = 5, maxstep = 2, rules = Dict(0 => 0)))

    settings = (colors = 5, bins = 5, maxstep = 2, lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0)
    uniform = build(MyEntryMixModel, settings)
    @test size(uniform.chances) == (3, 5, 5) && all(uniform.chances .≈ 1 / 5)
    conformist = build(MyEntryMixModel, merge(settings, (conformity = 2.0,)))
    @test conformist.chances[2, 5, :] ≈ exp.(-2:2) ./ sum(exp.(-2:2))      # color 0, bin B: 0.012, 0.032, 0.086, 0.234, 0.636
    @test conformist.chances[2, 3, :] ≈ fill(1 / 5, 5)                     # bin 0: the conformity does not act
    rng = Xoshiro(1)
    @test drawrule(rng, build(MyEntryMixModel, merge(settings, (lean = 1000.0,))), 0) == 3124
    @test drawrule(rng, build(MyEntryMixModel, merge(settings, (lean = -1000.0,))), 0) == 0
    @test drawrule(rng, build(MyEntryMixModel, merge(settings, (hold = 1000.0,))), 0) == 1562
    @test rulesignals(drawrule(rng, build(MyEntryMixModel, merge(settings, (conformity = 1000.0,))), 0), 5, 2)[[1, 2, 4, 5]] == [-2, -2, 2, 2]
    drawn = [rulesignals(drawrule(rng, uniform, 0), 5, 2) for k in 1:20_000]
    @test all(a -> abs(count(==(a), reduce(vcat, drawn)) / 100_000 - 0.2) < 0.01, -2:2)
    @test_throws ArgumentError build(MyEntryMixModel, merge(settings, (colors = 3,)))
end

@testset "the chances at the largest step 1 are the chances of the package before" begin
    (h, J, mu) = (0.3, 1.7, 0.4)
    mix = build(MyEntryMixModel, (colors = 5, bins = 9, maxstep = 1, lean = h, conformity = J, hold = mu, pricesensitive = 0.0))
    for b in -4:4
        exponents = [h * a + J * (b / 4) * a - mu * abs(a) for a in -1:1]
        weights = exp.(exponents .- maximum(exponents))
        total = weights[1] + weights[2] + weights[3]
        @test mix.chances[2, b + 5, :] == weights ./ total            # bit for bit
    end
end
```

- [ ] **Step 6: Run the tests and see them fail**, then **change the policy, the entry mix, and their builders** (`src/Types.jl`, `src/Factory.jl`, `src/Rules.jl`)

Each builder checks `1 <= maxstep <= colors - 2`, which is $1 \le D \le 2K - 1$, and calls `_checkbins(bins, maxstep)`. The table of the policy holds `clamp(s + signal, -K, K)` for a middle color `s`. The exponent of the signal `a` in the entry mix is `lean[s] * (a / maxstep) + conformity[s] * (b / B) * (a / maxstep) - hold[s] * (abs(a) / maxstep)`. The function `drawrule(...)` takes one random number for each bin and chooses the signal by the running sum of the chances from the signal `-maxstep` upward, starting the sum at `0.0`, and returns the signal `maxstep` when the random number is not less than the last sum. The function `policytraits(...)` passes the largest step of the policy.

- [ ] **Step 7: Write the failing tests of the market**

In `test/helpers.jl`, give `smallmarket(...)` the keyword `maxstep = 1` and pass it to the entry mix and the market. In `test/test_market_build.jl`:

```julia
@testset "the largest step of a market" begin
    market = smallmarket(bins = 5, maxstep = 2)
    @test market.maxstep == 2 && market.powers == [1, 5, 25, 125, 625, 3125] && all(r -> 0 <= r < 3125, market.rules)
    @test traderpolicy(market, 1).maxstep == 2
    run = simulate(market, 50)
    @test size(run.record, 1) == 50
    @test_throws ArgumentError smallmarket(colors = 3, maxstep = 2)
    @test_throws ArgumentError smallmarket(bins = 29, maxstep = 2)
    other = build(MyEntryMixModel, (colors = 5, bins = 5, maxstep = 1, lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0))
    @test_throws ArgumentError setentrymix!(market, other)                     # the entry mix has another largest step
    small = smallmarket(bins = 5, maxstep = 1, mix = (lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0))
    small.rules .= 2930                                                         # a rule number of the largest step 2, in every seat
    small.colors .= 0                                                           # every player is social and at a middle color
    @test_throws ArgumentError SocialGraphMarkets._updatesocial!(small, fill(0, 1024), nothing)
end
```

Add a test that the market builder throws an `ArgumentError` for an entry mix whose largest step differs from the `maxstep` of the market. In `test/test_intentions.jl`, add a test set that builds the three-seat market of the test set that holds the line `graph.followed = [[2, 3], [1, 3], Int64[]]`, with `bins = 5` and `maxstep = 2`, sets `market.rules .= 2930`, and checks three hand cases with `SocialGraphMarkets._updatesocial!(market, orders, nothing)`:

```julia
    market.colors = [0, 1, -1]; market.lastorders = [1, 1, 1]
    # seats 1 and 2 read two Buy intentions: bin 2, signal 2. Seat 3 follows no one: bin 0, signal 0.
    @test market.colors == [2, 2, -1] && orders == [1, 1, 0]      # seat 1 jumps to the Buy end, seat 2 stops at it

    market.colors = [-1, 0, 0]; market.lastorders = [-1, -1, 0]
    # seats 1 and 2 each read one Sell and one Hold intention: bin -1, signal -1.
    @test market.colors == [-2, -1, 0] && orders == [-1, 0, 0]

    market.colors = [-1, 0, 0]; market.lastorders = [-1, -1, -1]
    # seats 1 and 2 read two Sell intentions: bin -2, signal -2. Seat 1 stops at the Sell end.
    @test market.colors == [-2, -2, 0] && orders == [-1, -1, 0]
```

In `test/test_simulate.jl`, give the helper `meansfromrules` of the test set "the trait means are the traits of the players now in the seats" the largest step, and add the case `(RandomTurnover(0.05), 5, 2)`, a market with five bins and `maxstep = 2`. In `test/test_fill.jl`, run each case of the test set "a player and its order stay together" a second time with `bins = 5` and `maxstep = 2`.

- [ ] **Step 8: Run the tests and see them fail**, then **change the market and the run functions** (`src/Types.jl`, `src/Factory.jl`, `src/Market.jl`, `src/Simulate.jl`, `src/SocialGraphMarkets.jl`)

The market builder checks `1 <= maxstep <= colors - 2`, calls `_checkbins(bins, maxstep)`, requires `data.entrymix.maxstep == maxstep`, and sets `market.powers = _rulepowers(bins, maxstep)`. In `_updatesocial!(...)`, a social player at a middle color `s` whose order does not wait moves to `clamp(s + _rulesignal(market.rules[i, s + K], bin, market.powers, market.maxstep), -K, K)`; the news and the panic stay as they are. The functions `_seattraits(...)`, `traderpolicy(...)`, and `setentrymix!(...)` pass or check the largest step of the market. Give every builder call in `test/`, `test/scaling.jl`, and `test/reference/make_reference.jl` the setting `maxstep = 1`. Do not write the files under `test/reference/` again.

- [ ] **Step 9: Run the package tests and the timing**

Run the package tests. Expected: every test passes, `test/test_reference.jl` included. Run `julia --project=. --startup-file=no test/scaling.jl`. Expected: `RESULT: PASS`, and each time per step at most 1.1 times the time of Step 1. The study tests fail until Task 2, because the study code does not pass `maxstep` yet.

- [ ] **Step 10: Commit**

Commit the changed files of `src/` and `test/` by name, with a message that says what the package now does.

### Task 2: The study code

**Files:**
- Modify: `studies/src/Settings.jl`, `studies/src/Runs.jl`
- Test: `studies/test/test_settings.jl`, `studies/test/test_runs.jl`, and every other file under `studies/test/` that calls a builder

**Interfaces:**
- Consumes: the builders of Task 1, which require `maxstep`.
- Produces: `baselinesettings()` has the entry `maxstep = 1`; `buildentrymix(settings)` and `buildmarket(settings)` pass `settings.maxstep`; `loadcase(folder)` returns settings with `maxstep = 1` for a case whose file has no `maxstep`.

- [ ] **Step 1: Write the failing tests**

In `studies/test/test_settings.jl`: `baselinesettings().maxstep == 1`; the market that `buildmarket(merge(baselinesettings(), (side = 16, bins = 5, maxstep = 2)))` builds has `market.maxstep == 2`; and the existing comparison of `buildmarket(...)` with a market built by hand passes with `maxstep = 1` in the hand-built market. In `studies/test/test_runs.jl`: the existing test of a case saved before the settings of 2026-12-11 also removes the line of `maxstep` from the saved settings file and checks that `loadcase(...)` returns `maxstep == 1`; and a case with `side = 16`, `bins = 5`, and `maxstep = 2` that is run, saved, and loaded returns `maxstep == 2` and the record that was saved.

- [ ] **Step 2: Run the study tests and see them fail**, then **change the study code**

Add `maxstep = 1` to `baselinesettings()` after `bins = 9`, pass `maxstep = settings.maxstep` in `buildentrymix(...)` and `buildmarket(...)`, and add `"maxstep"` to the keys that `loadcase(...)` fills in from the baseline settings. Update the docstrings of the three functions.

- [ ] **Step 3: Run both test suites**

Run the study tests and the package tests. Expected: every test passes. Then load one saved pilot case, read only, when the folder `studies/pilots/output/pilot1` exists: `loadcase(...)` of its first case returns `maxstep == 1`.

- [ ] **Step 4: Commit** the changed files of `studies/` by name.

### Task 3: The documentation

**Files:**
- Modify: `docs/src/model.md`, `docs/src/quickstart.md`, `docs/src/index.md`, `docs/src/library.md`, `docs/src/internals.md`, `README.md`
- Modify: the docstrings and header comments of `src/*.jl` and `studies/src/*.jl` that Tasks 1 and 2 left stating one color per step, three signals, or `3^bins` base rules

**Interfaces:**
- Consumes: the package and the study code of Tasks 1 and 2.
- Produces: pages and docstrings that are true for every largest step $D$.

- [ ] **Step 1: Find every statement to restate**

Search `docs/src`, `README.md`, `src`, and `studies/src` for: `3^`, `base 3`, `base-3`, `one color`, `{-1, 0, 1}`, `1/3`, `19,683`, `243`, and `Buy (` together with `Sell (`. List each hit in the task report with its decision: restated, or true as written and why.

- [ ] **Step 2: Restate the model page** (`docs/src/model.md`)

Section "The base rule, the rule number, and the policy" defines the largest step $D$, the signal from $-D$ to $D$, the rule number in base $2D + 1$, the number of base rules $(2D+1)^{2B+1}$, and the limit on the number of bins, as sections 3.1 and 3.2 of the spec state them. Section "The ladder and the news" gives the move as the color kept between $-K$ and $K$, with the example of the spec. Section "The entry mix" gives the formula and the example of section 3.3 of the spec. The table of section "Settings and their names in the code" gains the row of `maxstep`. Every sentence of the page that names a case says which largest step it has, and the examples of the page that use the package before say `maxstep = 1`.

- [ ] **Step 3: Restate the other pages, the README, and the docstrings**

Every code example builds its entry mix and its market with `maxstep`. The quick start and the README say in one sentence that `maxstep = 1` moves a trader one color in a step at most, with a link to the section of the model page. The pages `library.md` and `internals.md` list the new and the removed functions.

- [ ] **Step 4: Build the site and read it**

Run `julia --project=docs --startup-file=no docs/make.jl`. Expected: no warning and no error. Run the package tests and the study tests. Expected: every test passes. Compute every worked number of the changed page sections with the package and state the result in the task report. Read every changed paragraph and its neighbors.

- [ ] **Step 5: Commit** the changed files by name.
