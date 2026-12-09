# Pilot.jl — exploratory pilot of turnover, contrarian players, and fresh players.
# Not a confirmation study: the arms were chosen to see which lecture
# observations hold across starting markets before a protocol is written.
#   julia -t 12 --project=code code/open-market/Pilot.jl output/rebuilt/open-market-v1-pilot
include("Include.jl");

const OUT = output_directory(ARGS);
const L = 64;                          # rows and columns of the grid
const PRE = 1000;                      # steps before the rule switch
const POST = 3000;                     # steps after the rule switch
const H = 100.0;                       # dealer depth
const SEEDS = 740001:740020;           # pilot starting markets, used by no other study
const LATE = 500;                      # steps in the late window
const BLOCK = 20;                      # steps per trajectory point
const MINUTE = 1 / (252 * 390);        # length of one step (yr)
const FIRST_PAIR = (19280, 19286);     # baseline rule and switch rule
const SECOND_PAIR = (19287, 19341);

"""
    arm(name; pair, f, refresh, contrarians, contrarian_rule, open, noise, fresh, fresh_step, fresh_rule) -> NamedTuple

Describe one arm of the pilot.

### Arguments
- `name`: label of the arm.
- `pair = FIRST_PAIR`: the baseline rule and the switch rule.
- `f = 0.20`: fraction of interior traders who receive the switch rule.
- `refresh = 0.0`: turnover per step.
- `contrarians = 0.0`: fraction of contrarian players.
- `contrarian_rule = 377`: rule of the contrarian players.
- `open = :start`: the market opens at the first step (`:start`) or at the rule switch (`:switch`).
- `noise = 0.0`: volatility of the dealer noise (1/√yr).
- `fresh = 0.0`: fraction of fresh players.
- `fresh_step = PRE + 1000`: fresh players arrive after this step.
- `fresh_rule = -1`: rule of the fresh players. `-1` means the baseline rule.

### Returns
- A named tuple with the settings of the arm.
"""
function arm(name::String; pair::Tuple{Int64,Int64} = FIRST_PAIR, f::Float64 = 0.20, refresh::Float64 = 0.0,
    contrarians::Float64 = 0.0, contrarian_rule::Int64 = 377, open::Symbol = :start, noise::Float64 = 0.0,
    fresh::Float64 = 0.0, fresh_step::Int64 = PRE + 1000, fresh_rule::Int64 = -1)::NamedTuple

    # Fresh players follow the baseline rule unless the arm names another rule -
    rule_of_fresh_players = fresh_rule;
    if fresh_rule < 0
        rule_of_fresh_players = pair[1];
    end
    return (name = name, baseline = pair[1], switch = pair[2], f = f, refresh = refresh, contrarians = contrarians,
        contrarian_rule = contrarian_rule, open = open, noise = noise, fresh = fresh, fresh_step = fresh_step,
        fresh_rule = rule_of_fresh_players);
end

const CORE = [
    arm("closed"),
    arm("turnover-0.0001"; refresh = 1e-4),
    arm("turnover-0.001"; refresh = 1e-3),
    arm("turnover-0.01"; refresh = 1e-2),
    arm("contrarians-0.25-no-turnover"; contrarians = 0.25),
    arm("open-contrarians-0.05"; refresh = 1e-3, contrarians = 0.05),
    arm("open-contrarians-0.10"; refresh = 1e-3, contrarians = 0.10),
    arm("open-contrarians-0.25"; refresh = 1e-3, contrarians = 0.25),
    arm("open-contrarians-0.50"; refresh = 1e-3, contrarians = 0.50),
    arm("opens-at-switch-turnover-0.001"; refresh = 1e-3, open = :switch),
    arm("opens-at-switch-contrarians-0.25"; refresh = 1e-3, contrarians = 0.25, open = :switch),
    arm("fresh-0.25-baseline-rule"; fresh = 0.25),
    arm("fresh-0.25-rule-0"; fresh = 0.25, fresh_rule = 0),
    arm("second-pair-closed"; pair = SECOND_PAIR),
    arm("second-pair-turnover-0.001"; pair = SECOND_PAIR, refresh = 1e-3),
    arm("second-pair-open-contrarians-0.25"; pair = SECOND_PAIR, refresh = 1e-3, contrarians = 0.25),
    arm("noise-closed"; noise = 0.4),
    arm("noise-open-contrarians-0.25"; noise = 0.4, refresh = 1e-3, contrarians = 0.25),
    # A contrarian seat never follows the switch rule, so contrarians also lower
    # the number of switched traders. These arms separate the two effects.
    arm("seats-0.25-keep-baseline-rule"; refresh = 1e-3, contrarians = 0.25, contrarian_rule = 19280),
    arm("open-contrarians-0.10-same-switched"; f = 0.20 / 0.90, refresh = 1e-3, contrarians = 0.10),
    arm("open-contrarians-0.25-same-switched"; f = 0.20 / 0.75, refresh = 1e-3, contrarians = 0.25),
    arm("open-contrarians-0.25-f-0.35"; f = 0.35, refresh = 1e-3, contrarians = 0.25),
    arm("open-contrarians-0.25-f-0.50"; f = 0.50, refresh = 1e-3, contrarians = 0.25),
    arm("open-contrarians-0.25-f-0.75"; f = 0.75, refresh = 1e-3, contrarians = 0.25),
    arm("open-contrarians-0.25-f-1.00"; f = 1.00, refresh = 1e-3, contrarians = 0.25),
    # Fresh players who arrive after the Sell majority has formed.
    arm("fresh-0.25-baseline-rule-late"; fresh = 0.25, fresh_step = PRE + 2000),
];

# The lecture example's own setting: 25% switched, active technical traders, noise.
const LECTURE = [
    arm("lecture-closed"; f = 0.25, noise = 0.4),
    arm("lecture-turnover-0.001"; f = 0.25, noise = 0.4, refresh = 1e-3),
    arm("lecture-open-contrarians-0.25"; f = 0.25, noise = 0.4, refresh = 1e-3, contrarians = 0.25),
];

"""
    run_pair(job::NamedTuple) -> NamedTuple

Run one starting market twice, with the rule switch and without it, and
summarize both runs.

### Arguments
- `job`: one arm, with the fields `boundary` and `seed` added.

### Returns
- `(rows, trajectories)`: two summary rows and two sets of shortened trajectories.
"""
function run_pair(job::NamedTuple)::NamedTuple

    # Initialize -
    config = build_open_market_configuration(L = L, pre = PRE, post = POST, seed = job.seed, f = job.f, h = H,
        baseline_rule = job.baseline, switch_rule = job.switch);
    open_step = 1;
    if job.open == :switch
        open_step = PRE + 1;
    end
    settings = (refresh_rate = job.refresh, contrarian_fraction = job.contrarians,
        contrarian_rule = job.contrarian_rule, open_step = open_step, noise_volatility = job.noise,
        step_length = MINUTE, fresh_fraction = job.fresh, fresh_step = job.fresh_step, fresh_rule = job.fresh_rule);
    rows = NamedTuple[];
    trajectories = NamedTuple[];
    results = Dict{String,MyModelBSimulationResult}();
    steps = PRE + POST;
    before = PRE-LATE+1:PRE;                 # late window before the switch, for per-step series
    late = steps-LATE+1:steps;               # late window at the end
    state_before = PRE-LATE+2:PRE+1;         # the same windows for state series, which start at step 0
    state_late = steps-LATE+2:steps+1;

    # main loop: the switched market, then its control -
    for (role, switched) in (("switch", true), ("control", false))
        run = checked_open_run(config, settings; pre = PRE, boundary = job.boundary, switched = switched);
        result = run.result;
        history = run.observer.history;
        results[role] = result;

        # The first step after the switch with a Sell majority -
        sell = result.sell_fraction;
        onset = first_step_at_or_above(view(sell, PRE+2:steps+1), 0.5);
        filled = result.executed_buys .+ result.executed_sells;
        id = string(job.name, "|", job.boundary, "|", job.seed, "|", role);

        push!(rows, (id = id, arm = job.name, boundary = String(job.boundary), seed = job.seed, role = role,
            baseline = job.baseline, switch = job.switch, f = job.f, refresh = job.refresh,
            contrarians = job.contrarians, open = String(job.open), noise = job.noise,
            fresh = job.fresh, fresh_rule = job.fresh_rule,
            majority = (onset > 0), onset = onset,
            sell_before = mean(view(sell, state_before)),
            sell_late = mean(view(sell, state_late)),
            buy_before = mean(view(result.buy_fraction, state_before)),
            buy_late = mean(view(result.buy_fraction, state_late)),
            cash_below_price_before = mean(view(history, before, 7)),
            max_drawdown = compute_max_drawdown(result.prices[PRE+1:end]),
            price_at_switch = result.prices[PRE+1], price_final = result.prices[end],
            price_ratio = result.prices[end] / result.prices[PRE+1],
            filled_before = mean(view(filled, before)),
            filled_late = mean(view(filled, late)),
            log_return_sd_before = std(view(result.log_returns, before)),
            log_return_sd_late = std(view(result.log_returns, late)),
            no_shares_before = mean(view(history, before, 6)),
            no_shares_late = mean(view(history, late, 6)),
            cash_below_price_late = mean(view(history, late, 7)),
            replaced = sum(view(history, :, 1)),
            trader_cash_added = sum(view(history, :, 2)),
            trader_shares_added = sum(view(history, :, 3)),
            cash_error = run.cash_error, product_error = run.product_error,
            price_history_sha256 = array_digest(result.prices),
            sell_history_sha256 = array_digest(result.sell_fraction)));
        push!(trajectories, (id = id,
            price = block_means(result.prices ./ result.prices[PRE+1], 2, steps + 1, BLOCK),
            sell = block_means(sell, 2, steps + 1, BLOCK),
            filled = block_means(Float64.(filled), 1, steps, BLOCK)));
    end

    # The two markets share their history up to the switch -
    switch_result = results["switch"];
    control_result = results["control"];
    if switch_result.prices[1:PRE+1] != control_result.prices[1:PRE+1]
        error("paired prices differ before the switch");
    end
    if switch_result.sell_fraction[1:PRE+1] != control_result.sell_fraction[1:PRE+1]
        error("paired decisions differ before the switch");
    end
    return (rows = rows, trajectories = trajectories);
end

# The jobs: every core arm with technical traders held and active, then the lecture arms -
jobs = NamedTuple[];
for boundary in (:hold, :endogenous)
    for a in CORE
        for seed in SEEDS
            push!(jobs, merge(a, (boundary = boundary, seed = seed)));
        end
    end
end
for a in LECTURE
    for seed in SEEDS
        push!(jobs, merge(a, (boundary = :endogenous, seed = seed)));
    end
end

# main: run the jobs on all threads -
println(now(UTC), " starting ", 2 * length(jobs), " simulations; threads=", Threads.nthreads());
flush(stdout);
results = Vector{Any}(undef, length(jobs));
Threads.@threads :dynamic for i in eachindex(jobs)
    results[i] = run_pair(jobs[i]);
end

# Collect the rows and trajectories in job order, and write them -
rows = NamedTuple[];
trajectories = NamedTuple[];
for result in results
    append!(rows, result.rows);
    append!(trajectories, result.trajectories);
end
CSV.write(joinpath(OUT, "Run-Summary.csv"), DataFrame(rows));
for name in (:price, :sell, :filled)
    write_trajectories(joinpath(OUT, "Trajectory-$(name).csv"), trajectories, name);
end
println(now(UTC), " wrote ", length(rows), " runs to ", OUT);
