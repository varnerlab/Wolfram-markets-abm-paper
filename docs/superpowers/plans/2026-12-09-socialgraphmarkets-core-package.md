# SocialGraphMarkets Core Package Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Preserve the grid-market paper under a tag, then build `SocialGraphMarkets`, a documented and tested Julia package that runs the market of the design at 256 × 256 traders, with a Documenter.jl site.

**Architecture:** The repository root is the package. The code keeps the L16a idiom: `My...Model` mutable structs with empty constructors, `build(Type, NamedTuple)` factories, tag types chosen by dispatch, a callable policy, `step!`, and `simulate`. Per-trader state lives in flat vectors and one rule matrix, so a step costs time in proportion to the number of traders.

**Tech Stack:** Julia 1.12, `Random`, `Statistics`, `DataFrames`, `CSV`, `JLD2`, `Test`, `Documenter`.

**Spec:** `docs/superpowers/specs/2026-12-09-social-graph-market-studies-design.md`. Read section 5 (the model) and section 7.2 (records) before any task.

**This is plan 1 of 5.** Later plans: the four pilots, the campaigns, the figures, the manuscript. This plan ends with a package that those plans call.

**Reference code (read only, never edit):** the L16a code in
`/Users/jdv27/Desktop/julia_work/CHEME-5800-CourseRepository-Fall-2026/code/src/`:
`SocialMarket.jl`, `Types.jl` (lines 1708 to 1943), `Factory.jl` (lines 1899 to 2201), and
`StacksQueues.jl` (the `MyQueue` type). Copy its docstring layout and comment style.

## Global Constraints

- Julia 1.12. Commit `Manifest.toml` at the repository root, so that runs repeat with the same package versions.
- Code style, in every file under `src/`:
  - Documented top-level functions only. No nested functions, closures, `do` blocks, ternary chains, or `x || throw(...)` and `&& return` one-liners.
  - Explicit `for` loops and `if` blocks. A comment on each step says what the step does.
  - Every function and type has a docstring, private helpers (names that start with `_`) included, with the L16a layout: signature line, description, `### Arguments`, `### Returns`, `### Example`.
  - Signals and intentions use one code: Buy = `1`, Hold = `0`, Sell = `-1`.
- Docstring and doc prose rules: never start a sentence with a backticked name ("The `step!(...)` function runs…"). Name the thing at every mention; no "the above", "as before", or "below". Define every term at its first use.
- A run stores nothing per trader per step. Per-trader values are stored only in snapshots at chosen steps.
- The time of one step grows in proportion to the number of traders. The time to build a graph grows in proportion to its number of links.
- A run uses one thread. The same settings and seed give the same run.
- Git: every commit in this plan is local. Do not push, and do not move `main`, without the author's explicit go-ahead. End each commit message with `Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>`.
- Never run or edit anything in the CHEME 5800 or CHEME 5660 repositories.

## Review Focus

- **The price rises above the starting cash of a new player.** A new player then cannot pay for a share when it enters. It must stay for the step in which it enters and leave at the end of the next step, with no error and no endless loop inside one step. Test in Task 8.
- **A trader follows no one.** The first trader to join a preferential-attachment graph can have an empty follow set. Its bin is `0` in every step. Test in Task 6.
- **Extreme entry-mix settings.** A lean, conformity, or Hold preference of `±1000` must give chances of exactly `0` or `1`, with no `NaN` from overflow. Test in Task 3.
- **Every seat is price-sensitive, or none is.** An entry mix with `pricesensitive = 1.0` or `0.0` must run. Test in Task 9.
- **The panic group contains a price-sensitive trader, or the panic steps lie outside the run.** A panicking price-sensitive trader intends to sell; panic steps outside the run change nothing. Test in Task 9.

---

## File Structure

| File | Responsibility |
|---|---|
| `Project.toml`, `Manifest.toml` | The package `SocialGraphMarkets` and its pinned dependencies. |
| `src/SocialGraphMarkets.jl` | The module file: `using`, `include`, `export`, in the L16a layout. |
| `src/Queues.jl` | `MyQueue{T}`, copied from the L16a `StacksQueues.jl` with its docstrings. |
| `src/Types.jl` | Every type and tag type. |
| `src/Factory.jl` | Every `build(...)` method. |
| `src/Rules.jl` | Rule numbers, signals, the traits of a rule, the callable policy, draws from an entry mix. |
| `src/Graphs.jl` | The four `_followlists(...)` methods, `followercounts(...)`, `mostfollowed(...)`. |
| `src/Market.jl` | `neighborhoodbin(...)`, `dealerprice(...)`, the parts of a step, and `step!(...)`. |
| `src/Simulate.jl` | `simulate(...)`, `setentrymix!(...)`, `traderpolicy(...)`, the records. |
| `src/Files.jl` | `saverun(...)`, `loadrun(...)`, `savegraph(...)`, `loadgraph(...)`. |
| `test/runtests.jl` and one `test/test_<file>.jl` per source file | The test suite. |
| `test/scaling.jl` | A script that times a step at three market sizes. Not part of `runtests.jl`. |
| `docs/make.jl`, `docs/Project.toml`, `docs/src/*.md` | The Documenter.jl site. |
| `.github/workflows/Tests.yml`, `.github/workflows/Documentation.yml` | Run the tests and deploy the site to `gh-pages`. |

---

### Task 1: Preserve the grid-market paper and clear the working tree

**Files:**
- Create: sibling folder `/Users/jdv27/Desktop/julia_work/Wolfram-markets-abm-paper-grid-market-v1-snapshot/`
- Modify: `.gitignore`
- Remove from the working tree: `code/`, `output/`, `paper-arxiv/`, `tmp/`, `model.md`, `MEMORY.md`, `peer-review.md`, `peer-review-response.md`, `REVIEW_PROGRESS.md`, `Project.toml`, `Manifest.toml`, `docs/reviews/`, `docs/open-vs-closed-outline.md`, and every file in `docs/superpowers/specs/` and `docs/superpowers/plans/` dated before 2026-12-09.
- Keep: `LICENSE`, `README.md`, `VOICE_GUIDE.md`, `HOUSE_STYLE.md`, `PUBLICATION_STYLE.md`, `meng-project/`, `.gitattributes`, and the two files dated 2026-12-09 under `docs/superpowers/`.

**Interfaces:**
- Produces: tag `grid-market-v1` and branch `archive/grid-market-v1` at the last commit of the grid-market paper; working branch `social-graph-market` with a cleared tree.

- [ ] **Step 1: Copy the whole repository folder, ignored files included, to the snapshot folder**

```bash
cp -R /Users/jdv27/Desktop/julia_work/Wolfram-markets-abm-paper /Users/jdv27/Desktop/julia_work/Wolfram-markets-abm-paper-grid-market-v1-snapshot
```

Some old data files are ignored by git and exist nowhere else, so the copy must finish before anything is removed.

- [ ] **Step 2: Verify the copy**

Run: `diff -rq -x .superpowers <repo> <snapshot> | wc -l`
Expected: `0` (the `.superpowers/` folder holds a running viewer's log and is skipped)

- [ ] **Step 3: Commit the uncommitted grid-market work on an archive branch and tag it**

```bash
git switch -c archive/grid-market-v1
git add code docs/open-vs-closed-outline.md output/rebuilt/open-market-v1-pilot
git commit -m "Final state of the grid-market paper: open-market pilot and source changes"
git tag -a grid-market-v1 -m "The grid-market paper (When Selling Spreads), final state before the restart"
```

Do not add `docs/superpowers/specs/2026-12-09-*`, `docs/superpowers/plans/2026-12-09-*`, or `.superpowers/` in this commit.

- [ ] **Step 4: Start the working branch and remove the old files**

```bash
git switch -c social-graph-market
git rm -r -q <each path in the "Remove" list>
```

Then delete what git leaves behind in `code/`, `output/`, `paper-arxiv/`, and `tmp/` (ignored files that Step 1 already copied).

- [ ] **Step 5: Update `.gitignore`**

Add `.superpowers/`. Remove the line `Manifest*.toml` and the three `!output/rebuilt/...` lines under it, so that the root `Manifest.toml` of Task 2 is tracked.

- [ ] **Step 6: Verify and commit**

Run: `git ls-files | wc -l` — Expected: under 40.
Run: `git ls-tree -r --name-only grid-market-v1 | wc -l` — Expected: over 4,500.

```bash
git add -A .gitignore docs/superpowers
git commit -m "Clear the working tree for the social-graph market (old paper at tag grid-market-v1)"
```

---

### Task 2: Package skeleton, the queue, and rule numbers

**Files:**
- Create: `Project.toml`, `Manifest.toml`, `src/SocialGraphMarkets.jl`, `src/Queues.jl`, `src/Rules.jl`, `test/runtests.jl`, `test/test_queues.jl`, `test/test_rules.jl`

**Interfaces:**
- Produces:
  - `MyQueue{T}` with `push!`, `popfirst!`, `peek`, `isempty`, `length` (as in L16a).
  - `rulesignals(rule::Int64)::Vector{Int64}`: the nine signals of a base rule, for bins `-4` to `4`.
  - `rulenumber(signals::Vector{Int64})::Int64`: the inverse.
  - `rulesignal(rule::Int64, b::Int64)::Int64`: one signal, read from a table built once when the module loads.
  - `ruletraits(rule::Int64)::NamedTuple` with fields `lean` (mean signal), `conformity` (the sum of `b ⋅ a_b` over the bins, divided by `60`), `hold` (share of Hold signals), `rest` (the signal at bin `0`).

- [ ] **Step 1: Write the failing tests** in `test/test_rules.jl`

```julia
@testset "rule numbers" begin
    @test rulesignals(6426) == [-1, -1, -1, 0, 0, 1, 1, 1, -1]
    @test rulesignals(19305) == [-1, -1, -1, 0, 0, 0, 1, 1, 1]
    @test rulesignals(377) == [1, 1, 1, 0, 0, 0, -1, -1, -1]
    @test rulenumber(fill(0, 9)) == 9841
    @test rulenumber(fill(1, 9)) == 19682
    @test rulenumber(fill(-1, 9)) == 0
    for rule in (0, 377, 6426, 9841, 19305, 19682)
        @test rulenumber(rulesignals(rule)) == rule
    end
    @test rulesignal(6426, 3) == 1
    @test rulesignal(6426, 4) == -1
    @test_throws ArgumentError rulesignals(19683)
    @test_throws ArgumentError rulesignal(6426, 5)
end

@testset "rule traits" begin
    t = ruletraits(6426)
    @test t.lean ≈ -1 / 9
    @test t.conformity ≈ 11 / 60
    @test t.hold ≈ 2 / 9
    @test t.rest == 0
    @test ruletraits(19305).conformity ≈ 0.3
    @test ruletraits(377).conformity ≈ -0.3
end
```

`test/test_queues.jl`: a queue of `Int64` returns items in arrival order, `peek` does not remove, `length` and `isempty` agree.

- [ ] **Step 2: Run the tests to verify they fail**

Run: `julia --project=. --startup-file=no -e 'using Pkg; Pkg.test()'`
Expected: FAIL, `rulesignals` not defined.

- [ ] **Step 3: Write `Project.toml`** with `name = "SocialGraphMarkets"`, a new UUID, `version = "0.1.0"`, `authors = ["Jeffrey Varner"]`, the dependencies `Random`, `Statistics`, `DataFrames`, `CSV`, `JLD2`, a `[compat]` entry `julia = "1.12"`, and `Test` under `[extras]` and `[targets]`.

- [ ] **Step 4: Write `src/Queues.jl`, `src/Rules.jl`, and `src/SocialGraphMarkets.jl`**

Copy `MyQueue` and its five methods, with docstrings, from the L16a `StacksQueues.jl` (leave `MyStack` and `isbalanced` behind). The module file follows the L16a module file: a header comment, `using` lines with a comment each, `include` lines in dependency order, and an `export` list with one comment per name.

- [ ] **Step 5: Run the tests to verify they pass**

Run: `julia --project=. --startup-file=no -e 'using Pkg; Pkg.test()'`
Expected: PASS.

- [ ] **Step 6: Commit** `Project.toml`, `Manifest.toml`, `src/`, `test/`.

---

### Task 3: The policy and the entry mix

**Files:**
- Create: `src/Types.jl`, `src/Factory.jl`, `test/test_policy.jl`
- Modify: `src/Rules.jl`, `src/SocialGraphMarkets.jl`, `test/runtests.jl`

**Interfaces:**
- Consumes: `rulesignal`, `ruletraits` (Task 2).
- Produces:
  - `MyTraderPolicyModel` with fields `colors::Int64`, `rules::Dict{Int64, Int64}`, `table::Matrix{Int64}`, exactly as in L16a, and `build(MyTraderPolicyModel, (colors = 5, rules = Dict(-1 => R, 0 => R, 1 => R)))`.
  - `(policy::MyTraderPolicyModel)(s::Int64, b::Int64)::Int64`: the signal for middle color `s` and bin `b`.
  - `policytraits(policy::MyTraderPolicyModel)::NamedTuple`: the mean of each field of `ruletraits` over the policy's base rules.
  - `MyEntryMixModel` with fields `colors::Int64`, `lean::Dict{Int64, Float64}`, `conformity::Dict{Int64, Float64}`, `hold::Dict{Int64, Float64}` (each keyed by middle color, as the `rules` field of a policy is), `pricesensitive::Float64`, and `chances::Array{Float64, 3}` of size `(colors − 2) × 9 × 3` (index `s + K` for middle color `s`, then `b + 5`, then `a + 2`).
  - `build(MyEntryMixModel, (colors = 5, lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0))`. Each of `lean`, `conformity`, and `hold` is either one number, which every middle color then uses, or a `Dict` with one number per middle color, such as `lean = Dict(-1 => -0.2, 0 => 0.0, 1 => 0.2)`. Two methods of a private function `_percolor(value, colors)`, one for a `Float64` and one for a `Dict{Int64, Float64}`, turn either form into the stored `Dict`. A `Dict` that does not have exactly the middle colors as its keys throws an `ArgumentError`.
  - `drawrule(rng::AbstractRNG, mix::MyEntryMixModel, s::Int64)::Int64`: one rule number for middle color `s`; uses exactly nine draws of `rand(rng)`.
  - `drawpolicy(rng::AbstractRNG, mix::MyEntryMixModel)::MyTraderPolicyModel`: one base rule per middle color, drawn from color `-K + 1` up to `K - 1`.

For middle color `s`, the chance of signal `a` at bin `b` is `exp(h_s⋅a + J_s⋅(b/4)⋅a − μ_s⋅|a|)` divided by the sum of that expression over the three signals (spec section 5.2, item 1), where `h_s`, `J_s`, and `μ_s` are the lean, the conformity, and the Hold preference of middle color `s`. Subtract the largest exponent before `exp`, so that large settings cannot overflow.

- [ ] **Step 1: Write the failing tests** in `test/test_policy.jl`

```julia
@testset "policy" begin
    policy = build(MyTraderPolicyModel, (colors = 5, rules = Dict(-1 => 6426, 0 => 6426, 1 => 6426)))
    @test policy(0, 3) == 1
    @test policy.table[1, :] == fill(0, 9)        # the Sell end returns to color 0
    @test policy.table[5, :] == fill(0, 9)        # the Buy end returns to color 0
    @test policy.table[3, 8] == 1                 # color 0, bin 3: Buy moves to color 1
    @test_throws ArgumentError policy(2, 0)       # an end has no signal
    @test_throws ArgumentError build(MyTraderPolicyModel, (colors = 4, rules = Dict(0 => 1)))
    @test policytraits(policy).conformity ≈ 11 / 60
end

@testset "entry mix" begin
    uniform = build(MyEntryMixModel, (colors = 5, lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0))
    @test all(uniform.chances .≈ 1 / 3)
    buy = build(MyEntryMixModel, (colors = 5, lean = 0.5, conformity = 0.0, hold = 0.0, pricesensitive = 0.0))
    @test buy.chances[2, 5, 3] ≈ exp(0.5) / (exp(-0.5) + 1 + exp(0.5))   # color 0, bin 0, Buy
    @test size(buy.chances) == (3, 9, 3) && all(sum(buy.chances, dims = 3) .≈ 1)
    rng = Xoshiro(1)
    @test drawrule(rng, build(MyEntryMixModel, (colors = 5, lean = 1000.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0)), 0) == 19682
    @test drawrule(rng, build(MyEntryMixModel, (colors = 5, lean = -1000.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0)), 0) == 0
    @test drawrule(rng, build(MyEntryMixModel, (colors = 5, lean = 0.0, conformity = 0.0, hold = 1000.0, pricesensitive = 0.0)), 0) == 9841
    conformist = rulesignals(drawrule(rng, build(MyEntryMixModel, (colors = 5, lean = 0.0, conformity = 1000.0, hold = 0.0, pricesensitive = 0.0)), 0))
    @test conformist[1:4] == fill(-1, 4) && conformist[6:9] == fill(1, 4)
    @test !any(isnan, build(MyEntryMixModel, (colors = 5, lean = 1000.0, conformity = -1000.0, hold = 1000.0, pricesensitive = 0.0)).chances)
    rules = [drawrule(Xoshiro(k), uniform, 0) for k in 1:20_000]
    @test abs(sum(ruletraits(r).lean for r in rules) / 20_000) < 0.01
    @test_throws ArgumentError build(MyEntryMixModel, (colors = 5, lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 1.5))
end

@testset "entry mix with settings per middle color" begin
    rng = Xoshiro(2)
    mix = build(MyEntryMixModel, (colors = 5, lean = Dict(-1 => -1000.0, 0 => 0.0, 1 => 1000.0), conformity = 0.0, hold = 0.0, pricesensitive = 0.0))
    @test mix.lean[1] == 1000.0 && mix.conformity == Dict(-1 => 0.0, 0 => 0.0, 1 => 0.0)   # one number serves every middle color
    @test all(mix.chances[2, :, :] .≈ 1 / 3)                         # color 0 draws uniformly
    @test drawrule(rng, mix, -1) == 0 && drawrule(rng, mix, 1) == 19682
    policy = drawpolicy(rng, mix)
    @test policy.colors == 5 && policy.rules[-1] == 0 && policy.rules[1] == 19682
    @test_throws ArgumentError drawrule(rng, mix, 2)                   # color 2 is an end, not a middle color
    @test_throws ArgumentError build(MyEntryMixModel, (colors = 5, lean = Dict(0 => 0.0), conformity = 0.0, hold = 0.0, pricesensitive = 0.0))
    three = build(MyEntryMixModel, (colors = 3, lean = 0.3, conformity = 0.0, hold = 0.0, pricesensitive = 0.0))
    @test size(three.chances) == (1, 9, 3)                             # three colors: one middle color
end
```

- [ ] **Step 2: Run the tests to verify they fail.** Expected: FAIL, `MyTraderPolicyModel` not defined.
- [ ] **Step 3: Implement the two types in `src/Types.jl`, the two builders in `src/Factory.jl`, and the callable policy, `policytraits`, `drawrule`, and `drawpolicy` in `src/Rules.jl`.** The policy type, its builder, and the callable policy follow L16a line for line.
- [ ] **Step 4: Run the tests to verify they pass.**
- [ ] **Step 5: Commit.**

---

### Task 4: The four social graphs

**Files:**
- Create: `src/Graphs.jl`, `test/test_graphs.jl`
- Modify: `src/Types.jl`, `src/Factory.jl`, `src/SocialGraphMarkets.jl`, `test/runtests.jl`

**Interfaces:**
- Produces:
  - `AbstractSocialGraphKind` and the tag types `GridSocialGraph`, `RandomSocialGraph`, `PreferentialSocialGraph`, `SmallWorldSocialGraph`, as in L16a.
  - `MySocialGraphModel` with fields `kind::AbstractSocialGraphKind`, `followed::Vector{Vector{Int64}}`, `attention::Vector{Vector{Float64}}`. The L16a field `pricesensitive` is gone: every seat has a follow set, and the market records which seats hold price-sensitive players (Task 5).
  - `build(MySocialGraphModel, (kind = ..., number_of_traders = 65536, mean_followed = 4, attention = (0.5, 1.0), rewire = 0.1, seed = 1))`.
  - `followercounts(graph::MySocialGraphModel)::Vector{Int64}`.
  - `mostfollowed(graph::MySocialGraphModel, number::Int64; skip::Int64 = 0)::Vector{Int64}`: the traders ranked `skip + 1` to `skip + number` by followers, ties broken by trader number. This is the panic group of spec section 5.2, item 8.

Each `_followlists(kind, data, rng)` method must cost time in proportion to the number of links:
- Random and small world: pick each new target by drawing a trader at random and drawing again when the target is the trader itself or already followed.
- Preferential attachment: keep one vector that holds each joined trader once plus once per follower, and draw uniformly from that vector. A draw then picks a trader with a chance proportional to `1 +` its followers. The first trader to join follows no one.
- The number followed is a Poisson draw with mean `mean_followed`, at least `1`, from a private `_poisson(rng, mean)` function (multiply uniform draws until the product falls below `exp(-mean)`).

- [ ] **Step 1: Write the failing tests** in `test/test_graphs.jl`

```julia
const KINDS = (GridSocialGraph(), RandomSocialGraph(), PreferentialSocialGraph(), SmallWorldSocialGraph())
settings(kind; N = 4096, seed = 1) = (kind = kind, number_of_traders = N, mean_followed = 4, attention = (0.5, 1.0), rewire = 0.1, seed = seed)

@testset "graphs" begin
    for kind in KINDS
        graph = build(MySocialGraphModel, settings(kind))
        @test length(graph.followed) == 4096
        for i in 1:4096
            @test !(i in graph.followed[i])                              # no trader follows itself
            @test allunique(graph.followed[i])                           # no repeats
            @test length(graph.attention[i]) == length(graph.followed[i])
            @test all(w -> 0.5 <= w <= 1.0, graph.attention[i])
        end
        @test build(MySocialGraphModel, settings(kind)).followed == graph.followed          # a seed repeats
        @test sum(followercounts(graph)) == sum(length, graph.followed)
    end
    grid = build(MySocialGraphModel, settings(GridSocialGraph()))
    @test all(f -> length(f) == 4, grid.followed)
    @test all(==(4), followercounts(grid))
    @test sort(grid.followed[1]) == [2, 64, 65, 4033]                    # right, left (wrapped), down, up (wrapped)
    random = build(MySocialGraphModel, settings(RandomSocialGraph()))
    preferential = build(MySocialGraphModel, settings(PreferentialSocialGraph()))
    @test 3.8 < sum(length, random.followed) / 4096 < 4.3
    @test maximum(followercounts(preferential)) > 10 * maximum(followercounts(random))
    @test count(isempty, preferential.followed) == 1                     # the first trader to join
    hubs = mostfollowed(preferential, 40)
    counts = followercounts(preferential)
    @test issorted(counts[hubs], rev = true)
    @test minimum(counts[hubs]) >= maximum(counts[mostfollowed(preferential, 40; skip = 40)])
    @test_throws ArgumentError build(MySocialGraphModel, settings(GridSocialGraph(); N = 4000))
end

@testset "graph build time grows with the number of links" begin
    for kind in KINDS
        build(MySocialGraphModel, settings(kind; N = 4096))              # compile first
        small = minimum(@elapsed(build(MySocialGraphModel, settings(kind; N = 16384))) for _ in 1:3)
        large = minimum(@elapsed(build(MySocialGraphModel, settings(kind; N = 65536))) for _ in 1:3)
        @test large < 12 * small                                         # 4 times the links; 12 leaves room for noise
    end
end
```

- [ ] **Step 2: Run the tests to verify they fail.**
- [ ] **Step 3: Implement the types, the builder, the four `_followlists` methods, `_poisson`, `followercounts`, and `mostfollowed`.**
- [ ] **Step 4: Run the tests to verify they pass.**
- [ ] **Step 5: Commit.**

---

### Task 5: The dealer, the market type, and its builder

**Files:**
- Create: `src/Market.jl`, `test/helpers.jl`, `test/test_market_build.jl`
- Modify: `src/Types.jl`, `src/Factory.jl`, `src/SocialGraphMarkets.jl`, `test/runtests.jl`

**Interfaces:**
- Consumes: `MySocialGraphModel`, `MyEntryMixModel`, `drawrule`, `MyQueue`.
- Produces:
  - `MyOrderModel` with fields `trader`, `side`, `step` (L16a).
  - `MyDealerModel` with fields `cash::Float64`, `shares::Float64`, `limit::Int64`, and `build(MyDealerModel, (price = 100.0, depth = 5.0, number_of_traders = N, limit_per_trader = 10 / 225))`. The limit is `max(1, round(Int64, limit_per_trader ⋅ N))`.
  - `dealerprice(dealer::MyDealerModel)::Float64`.
  - Exit rules: `AbstractExitRule` with `NoExit()` (a closed market), `ExitWhenEmpty()`, and `RandomTurnover(chance::Float64)`.
  - Bin rounding: `AbstractBinRounding` with `RoundHalfTowardZero()` (the default) and `RoundHalfDown()` (the L16a rounding).
  - `MySocialMarketModel` with these fields:

| Field | Type | Meaning |
|---|---|---|
| `graph` | `MySocialGraphModel` | whom each seat follows |
| `dealer` | `MyDealerModel` | the dealer |
| `number_of_colors` | `Int64` | the number of hidden colors, an odd number at least `3` |
| `rules` | `Matrix{Int64}` | row `i`, column `s + K`: the rule number of trader `i` for middle color `s` |
| `pricesensitive` | `Vector{Bool}` | whether the player in each seat is price-sensitive |
| `colors` | `Vector{Int64}` | the hidden color of each trader |
| `lastorders` | `Vector{Int64}` | each trader's intention in the last step |
| `cash`, `holdings` | `Vector{Float64}`, `Vector{Int64}` | each trader's budget |
| `born` | `Vector{Int64}` | the step at which the player in each seat entered (`0` at the start) |
| `buyqueue`, `sellqueue` | `MyQueue{MyOrderModel}` | waiting orders |
| `news`, `patience`, `activity` | `Float64`, `Int64`, `Float64` | as in L16a |
| `windows`, `bands` | `Tuple{Float64, Float64}` | the ranges from which a price-sensitive player draws its window and band |
| `window`, `band`, `average`, `spread` | `Vector{Float64}` | one entry per seat; used only where `pricesensitive[i]` is true |
| `entrymix` | `MyEntryMixModel` | the mix from which a new player draws |
| `exitrule` | `AbstractExitRule` | how players leave |
| `rounding` | `AbstractBinRounding` | how the bin rounds halves |
| `startcash`, `startholdings` | `Float64`, `Int64` | the budget of a new player |
| `steps` | `Int64` | the number of steps run |
| `attentionrng`, `newsrng`, `pricerng`, `orderrng`, `entryrng` | `Xoshiro` | one random stream per mechanism |

  - `build(MySocialMarketModel, (graph = ..., dealer = ..., entrymix = ..., colors = 5, news = 0.01, patience = 5, activity = 0.1, windows = (10.0, 40.0), bands = (1.0, 2.0), cash = 1000.0, holdings = 10, exitrule = NoExit(), rounding = RoundHalfTowardZero(), seed = 1))`.
  - `_enter!(market::MySocialMarketModel, i::Int64, t::Int64)::Nothing`: put a new player in seat `i` at step `t`. It draws, from `entryrng`, whether the player is price-sensitive, then one rule per middle color with `drawrule(market.entryrng, market.entrymix, s)` (drawn for every player, used only by a social player), then a window and a band (drawn for every player). It sets cash, holdings, color `0`, intention `0`, `born[i] = t`, `average[i]` to the dealer's price, and `spread[i]` to 1% of that price.

The builder throws an `ArgumentError` for a `RandomTurnover` chance outside `0` to `1` and for an entry mix whose `colors` field differs from the `colors` of the market, and makes the checks of the L16a builder. It seeds a master generator `Xoshiro(seed)` and seeds the five streams, in the order of the table, each with `Xoshiro(rand(master, UInt64))`. It then calls `_enter!(market, i, 0)` for each seat in order.

- [ ] **Step 1: Write the failing tests.** The `smallmarket(...)` helper goes in `test/helpers.jl`, which `test/runtests.jl` includes first, because Tasks 6 to 10 use it. The test sets go in `test/test_market_build.jl`.

```julia
function smallmarket(; N = 1024, kind = PreferentialSocialGraph(), seed = 1, exitrule = NoExit(), mix = (lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 20 / 225), rounding = RoundHalfTowardZero())
    graph = build(MySocialGraphModel, (kind = kind, number_of_traders = N, mean_followed = 4, attention = (0.5, 1.0), rewire = 0.1, seed = seed))
    dealer = build(MyDealerModel, (price = 100.0, depth = 5.0, number_of_traders = N, limit_per_trader = 10 / 225))
    return build(MySocialMarketModel, (graph = graph, dealer = dealer, entrymix = build(MyEntryMixModel, merge((colors = 5,), mix)), colors = 5, news = 0.01, patience = 5,
        activity = 0.1, windows = (10.0, 40.0), bands = (1.0, 2.0), cash = 1000.0, holdings = 10, exitrule = exitrule, rounding = rounding, seed = seed))
end

@testset "dealer" begin
    dealer = build(MyDealerModel, (price = 100.0, depth = 5.0, number_of_traders = 225, limit_per_trader = 10 / 225))
    @test dealer.shares == 1125.0 && dealer.cash == 112500.0 && dealer.limit == 10
    @test dealerprice(dealer) == 100.0
    @test build(MyDealerModel, (price = 100.0, depth = 5.0, number_of_traders = 9, limit_per_trader = 0.001)).limit == 1
end

@testset "market build" begin
    market = smallmarket()
    @test size(market.rules) == (1024, 3)
    @test all(r -> 0 <= r <= 19682, market.rules)
    @test all(==(0), market.colors) && all(==(0), market.lastorders) && all(==(0), market.born)
    @test all(==(1000.0), market.cash) && all(==(10), market.holdings)
    @test 0.04 < sum(market.pricesensitive) / 1024 < 0.14            # about 20 / 225 = 0.089
    @test market.rules == smallmarket().rules                         # a seed repeats
    @test market.rules != smallmarket(seed = 2).rules
    @test isempty(market.buyqueue) && isempty(market.sellqueue) && market.steps == 0
    @test_throws ArgumentError smallmarket(exitrule = RandomTurnover(1.5))
    @test_throws ArgumentError smallmarket(mix = (colors = 3, lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0))   # the market has 5 colors
end
```

- [ ] **Step 2: Run the tests to verify they fail.**
- [ ] **Step 3: Implement the types, the builders, `dealerprice`, and `_enter!`.**
- [ ] **Step 4: Run the tests to verify they pass.**
- [ ] **Step 5: Commit.**

---

### Task 6: Intentions: the bin, the social traders, and the price-sensitive traders

**Files:**
- Create: `test/test_intentions.jl`
- Modify: `src/Market.jl`, `src/SocialGraphMarkets.jl`, `test/runtests.jl`

**Interfaces:**
- Consumes: the market type (Task 5), `rulesignal` (Task 2).
- Produces:
  - `neighborhoodbin(total::Int64, followed::Int64, rounding::AbstractBinRounding)::Int64`. With `followed == 0`, the bin is `0`. The value before rounding is `4 ⋅ total / followed`. The `RoundHalfDown()` method is the L16a formula `cld(8 ⋅ total − followed, 2 ⋅ followed)`. The `RoundHalfTowardZero()` method rounds to the nearest whole number and rounds a half toward `0`. Both use whole-number arithmetic only.
  - `_updatesocial!(market::MySocialMarketModel, orders::Vector{Int64}, panic::Union{Nothing, BitVector})::Nothing`: for each social seat, in seat order, add up the last intentions of the traders it looks at, find the bin, move the color by the ladder, apply news, apply the panic, store the color, and write the intention into `orders`.
  - `_updatepricesensitive!(market::MySocialMarketModel, orders::Vector{Int64}, panic::Union{Nothing, BitVector})::Nothing`: the L16a band rule for each price-sensitive seat.

Random draws, so that a run and its control share random numbers:
- Attention: exactly one `rand(attentionrng)` per followed trader per seat per step, for every seat, price-sensitive seats included.
- News: exactly one `u = rand(newsrng)` per seat per step. With `ν = market.news`, the color moves up when `u < ν / 2` and down when `ν / 2 <= u < ν`.
- Price-sensitive activity: exactly one `rand(pricerng)` per seat per step.

- [ ] **Step 1: Write the failing tests** in `test/test_intentions.jl`

```julia
@testset "bin" begin
    for total in -4:4
        @test neighborhoodbin(total, 4, RoundHalfTowardZero()) == total   # four followed: the bin is the sum
        @test neighborhoodbin(total, 4, RoundHalfDown()) == total
    end
    @test neighborhoodbin(3, 8, RoundHalfTowardZero()) == 1               # 1.5 rounds toward 0
    @test neighborhoodbin(-3, 8, RoundHalfTowardZero()) == -1             # -1.5 rounds toward 0
    @test neighborhoodbin(3, 8, RoundHalfDown()) == 1
    @test neighborhoodbin(-3, 8, RoundHalfDown()) == -2                   # the L16a rounding leans toward Sell
    @test neighborhoodbin(1, 2, RoundHalfTowardZero()) == 2
    @test neighborhoodbin(0, 0, RoundHalfTowardZero()) == 0               # a trader who follows no one
    for followed in 1:12, total in -followed:followed
        @test neighborhoodbin(-total, followed, RoundHalfTowardZero()) == -neighborhoodbin(total, followed, RoundHalfTowardZero())
        @test -4 <= neighborhoodbin(total, followed, RoundHalfDown()) <= 4
    end
end

@testset "social update" begin
    market = smallmarket(mix = (lean = 0.0, conformity = 0.0, hold = 1000.0, pricesensitive = 0.0))   # every rule is all Hold
    market.news = 0.0
    orders = fill(0, 1024)
    SocialGraphMarkets._updatesocial!(market, orders, nothing)
    @test all(==(0), market.colors) && all(==(0), orders)                 # all Hold, no news: nothing moves
    panic = falses(1024); panic[1:10] .= true
    SocialGraphMarkets._updatesocial!(market, orders, panic)
    @test all(==(-2), market.colors[1:10]) && all(==(-1), orders[1:10])   # the panic group is at the Sell end
    market = smallmarket(mix = (lean = 1000.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0))   # every rule is all Buy
    market.news = 0.0
    seen = Int64[]
    for t in 1:6
        orders = fill(0, 1024)
        SocialGraphMarkets._updatesocial!(market, orders, nothing)
        market.lastorders = orders
        push!(seen, market.colors[1])
    end
    @test seen == [1, 2, 0, 1, 2, 0]                                      # two steps up, show Buy, return to color 0
end
```

Add one test with a hand-built three-trader graph and attention weights of `1.0` that checks one bin and one ladder move against values worked out by hand, and one test that a trader with an empty follow set never leaves color `0` when its rule holds at bin `0`.

- [ ] **Step 2: Run the tests to verify they fail.**
- [ ] **Step 3: Implement `neighborhoodbin` (two methods), `_updatesocial!`, and `_updatepricesensitive!`.**
- [ ] **Step 4: Run the tests to verify they pass.**
- [ ] **Step 5: Commit.**

---

### Task 7: Orders: place, cancel, match, and the dealer

**Files:**
- Create: `test/test_orders.jl`
- Modify: `src/Market.jl`, `test/runtests.jl`

**Interfaces:**
- Produces, each following the matching numbered part of the L16a `step!` exactly:
  - `_placeorders!(market, orders::Vector{Int64}, t::Int64)::NamedTuple` with fields `buys`, `sells`, `rejected` (L16a part 3; the shuffle uses `orderrng`).
  - `_cancelorders!(market, t::Int64)::Int64` (part 4).
  - `_matchorders!(market)::NamedTuple` with fields `matched`, `canceled`, `rejected` (part 5).
  - `_dealerfill!(market)::NamedTuple` with fields `net` (the shares the dealer sold minus the shares it bought), `filled` (the number of orders it filled), and `rejected` (part 6; the dealer never sells its last share).
  - `_dropseatorders!(queue::MyQueue{MyOrderModel}, leaving::BitVector)::Int64`: remove every order whose trader is marked in `leaving`, in one pass, keeping the order of the other orders.

- [ ] **Step 1: Write the failing tests** in `test/test_orders.jl`

```julia
@testset "orders conserve cash and shares" begin
    market = smallmarket()
    shares = sum(market.holdings) + market.dealer.shares
    cash = sum(market.cash) + market.dealer.cash
    product = market.dealer.cash * market.dealer.shares
    rng = Xoshiro(3)
    for t in 1:200
        orders = rand(rng, -1:1, 1024)
        before = (dealerprice(market.dealer), market.dealer.shares)
        SocialGraphMarkets._placeorders!(market, orders, t)
        SocialGraphMarkets._cancelorders!(market, t)
        SocialGraphMarkets._matchorders!(market)
        filled = SocialGraphMarkets._dealerfill!(market)
        @test sum(market.holdings) + market.dealer.shares == shares
        @test sum(market.cash) + market.dealer.cash ≈ cash rtol = 1e-10
        @test market.dealer.cash * market.dealer.shares ≈ product rtol = 1e-10
        @test dealerprice(market.dealer) ≈ before[1] * (before[2] / (before[2] - filled.net))^2 rtol = 1e-10
        @test abs(filled.net) <= filled.filled <= market.dealer.limit
        @test all(>=(0), market.holdings) && all(>=(0.0), market.cash)
        @test market.dealer.shares >= 1.0
    end
end
```

Add hand-built cases: a Buy order from a trader with too little cash is rejected; an order older than `patience` steps is canceled; a trader's own Buy and Sell orders never trade with each other; `_dropseatorders!` removes exactly the marked traders' orders and keeps the others in order.

- [ ] **Step 2: Run the tests to verify they fail.**
- [ ] **Step 3: Implement the five functions.**
- [ ] **Step 4: Run the tests to verify they pass.**
- [ ] **Step 5: Commit.**

---

### Task 8: Leaving, entering, and `step!`

**Files:**
- Create: `test/test_step.jl`
- Modify: `src/Market.jl`, `src/SocialGraphMarkets.jl`, `test/runtests.jl`

**Interfaces:**
- Produces:
  - `_leavers!(rule::NoExit, market, t, leaving::BitVector)::Int64`, and the same for `ExitWhenEmpty` and `RandomTurnover`: mark the seats whose players leave at the end of step `t` and return their number.
    - `ExitWhenEmpty`: a player leaves when `holdings < 1`, or when `cash` is below the dealer's price at the end of step `t`, and only if `born[i] < t`. The rule covers social and price-sensitive players alike.
    - `RandomTurnover`: each seat leaves with the chance `rule.chance`, one `rand(entryrng)` per seat.
  - `step!(market::MySocialMarketModel, t::Int64; panic::Union{Nothing, BitVector} = nothing, leaverlog::Union{Nothing, Vector{NamedTuple}} = nothing)::NamedTuple`. Order of a step: social intentions, price-sensitive intentions, place, cancel, match, dealer, store `lastorders`, then leaving and entering. For each leaver, in seat order: append a row to `leaverlog` when one is given (fields `step`, `seat`, `age`, `pricesensitive`, `lean`, `conformity`, `hold`, `rest`, `cash`, `holdings`), then call `_enter!(market, i, t)`. The leavers' queued orders are removed with one call of `_dropseatorders!` per queue.
  - The returned NamedTuple has the fields `price`, `buys`, `sells`, `matched`, `dealer` (the dealer's net sale), `filled`, `canceled`, `rejected`, `buyqueue`, `sellqueue`, `left`.

- [ ] **Step 1: Write the failing tests** in `test/test_step.jl`

```julia
@testset "closed market" begin
    market = smallmarket()
    shares = sum(market.holdings) + market.dealer.shares
    cash = sum(market.cash) + market.dealer.cash
    for t in 1:300
        result = step!(market, t)
        @test result.left == 0
    end
    @test all(==(0), market.born)
    @test sum(market.holdings) + market.dealer.shares == shares
    @test sum(market.cash) + market.dealer.cash ≈ cash rtol = 1e-10
end

@testset "leave when empty" begin
    market = smallmarket(exitrule = ExitWhenEmpty(), mix = (lean = 0.5, conformity = 0.0, hold = 0.0, pricesensitive = 0.0))
    log = NamedTuple[]
    left = 0
    highest = 0.0
    for t in 1:1500
        left += step!(market, t; leaverlog = log).left
        price = dealerprice(market.dealer)
        highest = max(highest, price)
        for i in 1:1024
            if market.born[i] < t                                         # every player who did not just enter can trade both ways
                @test market.holdings[i] >= 1 && market.cash[i] >= price
            end
        end
    end
    @test left > 0 && length(log) == left
    @test all(row -> row.age >= 1, log)
    @test all(row -> row.holdings < 1 || row.cash < highest, log)   # every leaver was out of shares or short of cash
end

@testset "a new player who cannot pay stays one step" begin
    market = smallmarket(exitrule = ExitWhenEmpty(), mix = (lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0))
    market.news = 0.0                                                     # with no news, no trader reaches an end of the ladder in its first step
    market.dealer.cash = 5000.0 * market.dealer.shares                    # a price of 5,000, above the starting cash of 1,000
    first = step!(market, 1)
    @test first.left == 1024                                              # no trader trades in step 1, and none can pay: all leave
    @test all(==(1), market.born)
    second = step!(market, 2)
    @test second.left == 1024                                             # the players who entered at step 1 stayed for step 2
    @test all(==(2), market.born)
end

@testset "random turnover" begin
    market = smallmarket(exitrule = RandomTurnover(0.01))
    left = sum(step!(market, t).left for t in 1:200)
    @test 0.007 < left / (200 * 1024) < 0.013
end
```

- [ ] **Step 2: Run the tests to verify they fail.**
- [ ] **Step 3: Implement the three `_leavers!` methods and `step!`.**
- [ ] **Step 4: Run the tests to verify they pass.**
- [ ] **Step 5: Commit.**

---

### Task 9: `simulate`, the records, and changing the entry mix

**Files:**
- Create: `src/Simulate.jl`, `test/test_simulate.jl`
- Modify: `src/SocialGraphMarkets.jl`, `test/runtests.jl`

**Interfaces:**
- Produces:
  - `simulate(market::MySocialMarketModel, number_of_steps::Int64; panicgroup::Vector{Int64} = Int64[], panicsteps::UnitRange{Int64} = 1:0, snapshots::Vector{Int64} = Int64[])::NamedTuple`. The run continues from `market.steps`, as in L16a. The result has four fields:
    - `record::DataFrame`, one row per step, with the columns `step`, `price`, `buyshare`, `sellshare`, `buys`, `sells`, `matched`, `dealer`, `filled`, `canceled`, `rejected`, `buyqueue`, `sellqueue`, `left`, `canbuy`, `cansell`, `pricesensitive`, `meanlean`, `meanconformity`, `meanhold`. The `buyshare` and `sellshare` columns are shares of the social traders. The `canbuy` and `cansell` columns are shares of all traders. The three `mean...` columns average `ruletraits` over the rules of the social traders. In a market with no social traders, the two shares and the three means are `0.0`.
    - `colorcounts::Matrix{Int64}`, row `k` and column `s + K + 1`: the number of social traders at color `s` during the `k`-th step of the run, counted before any player leaves. (Ruling during execution, 2026-12-09: the `buyshare` and `sellshare` columns and `colorcounts` describe the players who held the seats during the step; `canbuy`, `cansell`, `pricesensitive`, and the three `mean...` columns describe the market at the end of the step, after new players are seated. The `step!(...)` function has an optional keyword `colorcount` for the count.)
    - `snapshots::Vector{NamedTuple}`, one per step in `snapshots` that the run reaches, with the fields `step`, `colors`, `cash`, `holdings`, `age`, `rules`, `pricesensitive` (copies).
    - `leavers::DataFrame`, one row per leaver, with the fields of the `leaverlog` of Task 8.
  - `setentrymix!(market::MySocialMarketModel, mix::MyEntryMixModel)::MySocialMarketModel`: new players draw from `mix` from the next step on. An entry mix with a different number of colors throws an `ArgumentError`.
  - `traderpolicy(market::MySocialMarketModel, i::Int64)::MyTraderPolicyModel`: the policy of the player in seat `i`, built from `market.rules`.

- [ ] **Step 1: Write the failing tests** in `test/test_simulate.jl`

```julia
@testset "a seed repeats a run" begin
    first = simulate(smallmarket(exitrule = ExitWhenEmpty()), 400)
    second = simulate(smallmarket(exitrule = ExitWhenEmpty()), 400)
    other = simulate(smallmarket(exitrule = ExitWhenEmpty(), seed = 2), 400)
    @test first.record == second.record && first.leavers == second.leavers && first.colorcounts == second.colorcounts
    @test first.record.price != other.record.price
end

@testset "records" begin
    run = simulate(smallmarket(), 300; snapshots = [1, 150, 300, 999])
    @test size(run.record, 1) == 300 && run.record.step == collect(1:300)
    @test size(run.colorcounts) == (300, 5)
    @test [s.step for s in run.snapshots] == [1, 150, 300]                 # step 999 is outside the run
    @test length(run.snapshots[2].colors) == 1024 && all(==(150), run.snapshots[2].age)
    @test all(0 .<= run.record.buyshare .<= 1) && all(0 .<= run.record.canbuy .<= 1)
    market = smallmarket()
    simulate(market, 100)
    more = simulate(market, 50)
    @test more.record.step == collect(101:150)                              # the run continues
end

@testset "a panic run matches its control before the panic" begin
    graph = build(MySocialGraphModel, (kind = PreferentialSocialGraph(), number_of_traders = 1024, mean_followed = 4, attention = (0.5, 1.0), rewire = 0.1, seed = 1))
    group = mostfollowed(graph, 10)
    quiet = simulate(smallmarket(), 400)
    panic = simulate(smallmarket(), 400; panicgroup = group, panicsteps = 201:250)
    @test quiet.record[1:200, :] == panic.record[1:200, :]
    @test sum(panic.record.sellshare[201:250]) > sum(quiet.record.sellshare[201:250])
    @test simulate(smallmarket(), 400; panicgroup = group, panicsteps = 900:950).record == quiet.record   # panic steps outside the run
end

@testset "entry mix" begin
    market = smallmarket(exitrule = RandomTurnover(0.01), mix = (lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0))
    before = simulate(market, 300)
    setentrymix!(market, build(MyEntryMixModel, (colors = 5, lean = -1.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0)))
    after = simulate(market, 600)
    @test after.record.meanlean[end] < before.record.meanlean[end] - 0.2   # the market drifts toward the Sell lean
    @test after.record.price[end] < before.record.price[end]
    @test traderpolicy(market, 1).rules[0] == market.rules[1, 2]
end

@testset "all or no price-sensitive traders" begin
    for q in (0.0, 1.0)
        run = simulate(smallmarket(mix = (lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = q)), 100)
        @test all(==(round(Int64, q * 1024)), run.record.pricesensitive)
        @test !any(isnan, run.record.meanlean) && !any(isnan, run.record.buyshare)   # a market with no social traders reports 0.0
    end
    market = smallmarket(mix = (lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 1.0))
    run = simulate(market, 10; panicgroup = [1, 2, 3], panicsteps = 5:10)
    @test all(==(-1), market.lastorders[1:3])                               # panicking price-sensitive traders intend to sell
    @test run.record.sells[5] >= 3                                          # and place Sell orders
end
```

- [ ] **Step 2: Run the tests to verify they fail.**
- [ ] **Step 3: Implement `simulate`, `setentrymix!`, and `traderpolicy`.** Preallocate one vector per column of the record and build the DataFrame after the loop.
- [ ] **Step 4: Run the tests to verify they pass.**
- [ ] **Step 5: Commit.**

---

### Task 10: Saving and loading runs and graphs

**Files:**
- Create: `src/Files.jl`, `test/test_files.jl`
- Modify: `src/SocialGraphMarkets.jl`, `test/runtests.jl`

**Interfaces:**
- Produces:
  - `saverun(folder::String, run::NamedTuple)::String`: write `record.csv`, `leavers.csv`, and `snapshots.jld2` (the snapshots and `colorcounts`) into `folder`, creating the folder; return the folder.
  - `loadrun(folder::String)::NamedTuple`: read the three files into the NamedTuple that `simulate` returns.
  - `savegraph(path::String, graph::MySocialGraphModel)::String` and `loadgraph(path::String)::MySocialGraphModel` (one `.jld2` file; the kind is stored by name).

- [ ] **Step 1: Write the failing test:** save a 200-step run with two snapshots and a preferential-attachment graph into `mktempdir()`, load both, and test that every field equals the original (`record`, `leavers`, `colorcounts`, each snapshot field, `followed`, `attention`, and the type of `kind`).
- [ ] **Step 2: Run the tests to verify they fail.**
- [ ] **Step 3: Implement the four functions.**
- [ ] **Step 4: Run the tests to verify they pass.**
- [ ] **Step 5: Commit.**

---

### Task 11: The time of a step at paper sizes

**Files:**
- Create: `test/scaling.jl`

**Interfaces:**
- Consumes: everything above.
- Produces: a script, run as `julia --project=. --startup-file=no test/scaling.jl`, that prints one row per market size and exits with status `1` when a check fails.

- [ ] **Step 1: Write the script.** For each kind of graph and for 64², 128², and 256² traders: build an open market (`ExitWhenEmpty()`, the L16a settings of Task 5, price-sensitive chance `20 / 225`), run 200 steps to warm up, then time 200 more steps three times and keep the fastest. Print the size, the seconds per step, and the seconds per step per trader. Then run one 512² market for 100 steps and print its time.

Checks:
- For each kind, the seconds per step at 256² are less than 32 times the seconds per step at 64² (16 times is proportional).
- The 512² run finishes.

- [ ] **Step 2: Run the script.** Expected: every check passes. If a check fails, profile `step!` and fix the cause before going on; the usual causes are a search through a vector inside the trader loop and a vector allocated in every step.
- [ ] **Step 3: Record the printed table in the commit message and commit.** The table is the input to the run budget of the pilot plan.

---

### Task 12: The Documenter.jl site, the README, and the workflows

**Files:**
- Create: `docs/Project.toml`, `docs/make.jl`, `docs/src/index.md`, `docs/src/model.md`, `docs/src/quickstart.md`, `docs/src/library.md`, `docs/src/internals.md`, `.github/workflows/Tests.yml`, `.github/workflows/Documentation.yml`
- Modify: `README.md` (replace its whole text)

**Interfaces:**
- Consumes: every exported name and its docstring.
- Produces: a site that builds locally with no warnings.

- [ ] **Step 1: Write `docs/make.jl`** after the CHEME 5800 `docs/make.jl`: `sitename = "SocialGraphMarkets.jl"`, `modules = [SocialGraphMarkets]`, `checkdocs = :exports`, and `warnonly = false`, so that an exported name with no docstring fails the build. `deploydocs(repo = "github.com/varnerlab/Wolfram-markets-abm-paper.git", devbranch = "main", push_preview = false)`. In `docs/Project.toml`, list `Documenter` and `SocialGraphMarkets` with `[sources] SocialGraphMarkets = { path = ".." }`.
- [ ] **Step 2: Write the pages.**
  - `index.md`: what the package is, how to install it, and links to the other pages.
  - `model.md`: the model of spec section 5 in full, with its equations: the graph, the hidden color and the ladder, the bin and its rounding, the base rule and the rule number, the entry mix, leaving and entering, the price-sensitive traders, the queues, and the dealer. State each symbol at its first use.
  - `quickstart.md`: one worked example that builds a 64 × 64 open market, runs it, changes the entry mix, runs it again, and reads the record. Every code block runs as a doctest or an `@example` block.
  - `library.md`: every exported name, grouped by source file, with `@docs` blocks.
  - `internals.md`: every private function, with an `@autodocs` block (`Public = false`).
- [ ] **Step 3: Build the site.**

Run: `julia --project=docs --startup-file=no -e 'using Pkg; Pkg.instantiate(); include("docs/make.jl")'`
Expected: the build finishes with no warning and no error, and `docs/build/index.html` exists. (The `deploydocs` call does nothing outside GitHub Actions.)

- [ ] **Step 4: Read every page of the built site in a browser.** For each paragraph, check that each term is defined by that point, that each formula says which case it covers, and that the page agrees with the code and with spec section 5. Scan every docstring for a sentence that starts with a backtick.
- [ ] **Step 5: Write the two workflows.** `Tests.yml` runs `Pkg.test()` on Julia 1.12 on pushes and pull requests to `main`. `Documentation.yml` builds the site on pushes to `main` and deploys it to `gh-pages` with `GITHUB_TOKEN` (`permissions: contents: write`).
- [ ] **Step 6: Replace `README.md`:** what the repository holds (the package, and later the studies and the manuscript), the install command, a five-line quick start, a link to the site, and one sentence that the earlier grid-market paper is at the tag `grid-market-v1`.
- [ ] **Step 7: Run the whole test suite once more and commit.**

Run: `julia --project=. --startup-file=no -e 'using Pkg; Pkg.test()'`
Expected: PASS.

- [ ] **Step 8: Stop and ask the author** before any of these: merging `social-graph-market` into `main`, pushing `main`, pushing the tag `grid-market-v1` and the branch `archive/grid-market-v1`, and turning on GitHub Pages for the `gh-pages` branch.
