# PilotEntryShift.jl — exploratory second test of the entry mix: the rule switch
# as a change in who enters. All traders start on Rule 19280. From step PRE+1
# on, a new player brings Rule 19286 with probability `share` and Rule 19280
# otherwise. The control keeps the old entry mix and has the same turnover and
# dealer noise.
#   julia -t 12 --project=code code/open-market/PilotEntryShift.jl output/rebuilt/open-market-v1-pilot
include("Include.jl");

const OUT = output_directory(ARGS);
const L = 64;                    # rows and columns of the grid
const PRE = 1000;                # steps before the entry mix changes
const WINDOW = 500;              # steps in the late window
const SEEDS = 740001:740020;     # pilot starting markets
const BASE = 19280;              # rule of the starting traders
const NEW = 19286;               # rule that new players bring after the change
const N = (L - 2)^2;             # number of interior traders
# Turnover per step, steps after the change, and steps per trajectory point -
const RATES = [
    (refresh = 1e-4, post = 10_000, block = 50),
    (refresh = 1e-3, post = 3000, block = 20),
    (refresh = 1e-2, post = 3000, block = 20),
];
const SHARES = [0.10, 0.15, 0.25, 0.50, 1.00];

"""
    run_group(job::NamedTuple) -> NamedTuple

Run one starting market with no change in the entry mix, and then once for each
share of new players who bring Rule 19286.

### Arguments
- `job`: the fields `refresh`, `post`, `block`, `boundary`, and `seed`.

### Returns
- `(rows, trajectories)`: one summary row and one set of shortened trajectories per share.
"""
function run_group(job::NamedTuple)::NamedTuple

    # Initialize -
    post = job.post;
    steps = PRE + post;
    config = build_open_market_configuration(L = L, pre = PRE, post = post, seed = job.seed, f = 0.20, h = 100.0,
        baseline_rule = BASE);
    common = (refresh_rate = job.refresh, noise_volatility = 0.4);
    rows = NamedTuple[];
    trajectories = NamedTuple[];

    # The control: no change in who enters -
    control = checked_open_run(config, common; pre = PRE, boundary = job.boundary, switched = false).result;
    control_price = control.prices[PRE+1:steps+1] ./ control.prices[PRE+1];

    # main loop: one run per share -
    for share in SHARES
        entry = build(MyEntryMix, (kind = :rules, rules = [BASE, NEW], weights = [1 - share, share]));
        settings = merge(common, (entry = entry, entry_step = PRE + 1, track_rule = NEW));
        run = checked_open_run(config, settings; pre = PRE, boundary = job.boundary, switched = false);
        result = run.result;
        history = run.observer.history;

        # The run and its control share their history up to the change -
        if result.prices[1:PRE+1] != control.prices[1:PRE+1] || result.sell_fraction[1:PRE+1] != control.sell_fraction[1:PRE+1]
            error("the run and its control differ before the change");
        end
        if all(iszero, history[1:PRE, 10]) == false
            error("a trader brought the new rule before the change");
        end

        # Series after the change. Index k is k steps after the change; the price starts at the change -
        new_share = history[PRE+1:steps, 10] ./ N;
        sell = result.sell_fraction[PRE+2:steps+1];
        price = result.prices[PRE+1:steps+1] ./ result.prices[PRE+1];
        onset = first_step_at_or_above(sell, 0.5);
        peak = argmax(price) - 1;
        filled = result.executed_buys .+ result.executed_sells;

        # The share of the new rule when the majority forms and when the price peaks -
        new_share_at_onset = NaN;
        if onset > 0
            new_share_at_onset = new_share[onset];
        end
        new_share_at_peak = 0.0;
        if peak > 0
            new_share_at_peak = new_share[peak];
        end

        push!(rows, (refresh = job.refresh, post = post, boundary = String(job.boundary), seed = job.seed, share = share,
            majority = (onset > 0), onset = onset, new_share_at_onset = new_share_at_onset,
            steps_to_17 = first_step_at_or_above(new_share, 0.175), steps_to_20 = first_step_at_or_above(new_share, 0.20),
            new_share_final = new_share[end], sell_late = mean(view(sell, post-WINDOW+1:post)),
            price_peak = maximum(price), peak_step = peak, new_share_at_peak = new_share_at_peak,
            price_final = price[end], max_drawdown = compute_max_drawdown(result.prices[PRE+1:end]),
            control_price_final = control.prices[end] / control.prices[PRE+1],
            control_max_drawdown = compute_max_drawdown(control.prices[PRE+1:end]),
            control_sell_max = maximum(view(control.sell_fraction, PRE+2:steps+1)),
            filled_before = mean(view(filled, PRE-WINDOW+1:PRE)), filled_late = mean(view(filled, steps-WINDOW+1:steps))));
        id = string(job.refresh, "|", job.boundary, "|", job.seed, "|", share);
        push!(trajectories, (id = id, price = block_means(price, 2, post + 1, job.block),
            sell = block_means(sell, 1, post, job.block),
            new_share = block_means(new_share, 1, post, job.block),
            control_price = block_means(control_price, 2, post + 1, job.block)));
    end
    return (rows = rows, trajectories = trajectories);
end

# The jobs -
jobs = NamedTuple[];
for seed in SEEDS
    for boundary in (:hold, :endogenous)
        for rate in RATES
            push!(jobs, merge(rate, (boundary = boundary, seed = seed)));
        end
    end
end

# main: run the jobs on all threads -
results = Vector{Any}(undef, length(jobs));
Threads.@threads :dynamic for i in eachindex(jobs)
    results[i] = run_group(jobs[i]);
end

# Collect the rows and trajectories in job order, and write them -
rows = NamedTuple[];
trajectories = NamedTuple[];
for result in results
    append!(rows, result.rows);
    append!(trajectories, result.trajectories);
end
CSV.write(joinpath(OUT, "Entry-Shift-Summary.csv"), DataFrame(rows));
for name in (:price, :sell, :new_share, :control_price)
    write_trajectories(joinpath(OUT, "Entry-Shift-Trajectory-$(name).csv"), trajectories, name);
end
println("wrote ", length(jobs) * (length(SHARES) + 1), " runs");
