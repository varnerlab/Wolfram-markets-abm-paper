# PilotEntryMix.jl — exploratory first test of the entry mix. No rule switch:
# every run is one open market with dealer noise in which new players bring
# their own rules.
#   julia -t 12 --project=code code/open-market/PilotEntryMix.jl output/rebuilt/open-market-v1-pilot
include("Include.jl");

const OUT = output_directory(ARGS);
const L = 64;                    # rows and columns of the grid
const STEPS = 4000;              # steps in one run
const WINDOW = 500;              # steps in the late window
const BLOCK = 20;                # steps per trajectory point
const SEEDS = 740001:740020;     # pilot starting markets
const BASE = 19280;              # rule of the starting traders
const SPREADS = (0.02, 0.05, 0.10, 0.20, 0.50);

"""
    run_one(job::NamedTuple) -> NamedTuple

Run one open market with no rule switch and summarize it.

### Arguments
- `job`: the fields `mix` (label), `entry` (the entry mix), `from_start`, `refresh`, `boundary`, and `seed`.

### Returns
- `(row, trajectory)`: one summary row and the shortened trajectories.
"""
function run_one(job::NamedTuple)::NamedTuple

    # Run the market. The switch rule is never activated -
    config = build_open_market_configuration(L = L, pre = STEPS - 1, post = 1, seed = job.seed, f = 0.20, h = 100.0,
        baseline_rule = BASE);
    settings = (refresh_rate = job.refresh, noise_volatility = 0.4, entry = job.entry, start_from_mix = job.from_start);
    run = checked_open_run(config, settings; pre = STEPS - 1, boundary = job.boundary, switched = false);
    result = run.result;
    history = run.observer.history;

    # The late window, for per-step series and for state series -
    late = STEPS-WINDOW+1:STEPS;
    state_late = STEPS-WINDOW+2:STEPS+1;
    filled = result.executed_buys .+ result.executed_sells;

    # Step-to-step price moves after the first 1,000 steps -
    returns = view(result.log_returns, 1001:STEPS);
    centered = returns .- mean(returns);
    row = (mix = job.mix, refresh = job.refresh, boundary = String(job.boundary), seed = job.seed,
        buy_late = mean(view(result.buy_fraction, state_late)), hold_late = mean(view(result.hold_fraction, state_late)),
        sell_late = mean(view(result.sell_fraction, state_late)),
        sell_sd_late = std(view(result.sell_fraction, state_late)),
        sell_max = maximum(view(result.sell_fraction, 102:STEPS+1)), buy_max = maximum(view(result.buy_fraction, 102:STEPS+1)),
        price_1000 = result.prices[1001] / result.prices[1], price_final = result.prices[end] / result.prices[1],
        price_min = minimum(result.prices) / result.prices[1], price_max = maximum(result.prices) / result.prices[1],
        max_drawdown = compute_max_drawdown(result.prices),
        filled_late = mean(view(filled, late)),
        return_sd = std(returns), return_kurtosis = mean(centered .^ 4) / mean(centered .^ 2)^2,
        largest_step_fall = -minimum(returns), largest_step_rise = maximum(returns),
        cash_below_price_late = mean(view(history, late, 7)), no_shares_late = mean(view(history, late, 6)),
        own_rule_final = history[end, 9] / (L - 2)^2);
    id = string(job.mix, "|", job.refresh, "|", job.boundary, "|", job.seed);
    trajectory = (id = id, price = block_means(result.prices ./ result.prices[1], 2, STEPS + 1, BLOCK),
        sell = block_means(result.sell_fraction, 2, STEPS + 1, BLOCK),
        buy = block_means(result.buy_fraction, 2, STEPS + 1, BLOCK));
    return (row = row, trajectory = trajectory);
end

# The entry mixes: the seat rule, then any rule and five spreads, for new players only and for all traders -
mixes = NamedTuple[];
push!(mixes, (label = "seat rule", entry = build(MyEntryMix, (kind = :seat,)), from_start = false));
for from_start in (false, true)
    who = ", new players";
    if from_start == true
        who = ", all traders";
    end
    push!(mixes, (label = "any rule" * who, entry = build(MyEntryMix, (kind = :uniform,)), from_start = from_start));
    for change in SPREADS
        push!(mixes, (label = "spread $(change)" * who,
            entry = build(MyEntryMix, (kind = :spread, rule = BASE, change = change)), from_start = from_start));
    end
end

# The jobs -
jobs = NamedTuple[];
for seed in SEEDS
    for boundary in (:hold, :endogenous)
        for refresh in (1e-3, 1e-2)
            for mix in mixes
                push!(jobs, (mix = mix.label, entry = mix.entry, from_start = mix.from_start, refresh = refresh,
                    boundary = boundary, seed = seed));
            end
        end
    end
end

# main: run the jobs on all threads -
results = Vector{Any}(undef, length(jobs));
Threads.@threads :dynamic for i in eachindex(jobs)
    results[i] = run_one(jobs[i]);
end

# Collect the rows and trajectories in job order, and write them -
rows = NamedTuple[];
trajectories = NamedTuple[];
for result in results
    push!(rows, result.row);
    push!(trajectories, result.trajectory);
end
CSV.write(joinpath(OUT, "Entry-Mix-Summary.csv"), DataFrame(rows));
for name in (:price, :sell, :buy)
    write_trajectories(joinpath(OUT, "Entry-Mix-Trajectory-$(name).csv"), trajectories, name);
end
println("wrote ", length(jobs), " runs");
