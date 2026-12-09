# PilotTradingHours.jl — exploratory first test of trading hours. Five days of
# 1,440 one-minute steps: 390 steps of regular hours, then 1,050 steps with the
# exchange closed. The entry mix changes at the open of day 2: a new player
# brings Rule 19286 with probability `share`. The control has no change. One
# setting, `activity`, scales the orders that reach the dealer, the arrival of
# new players, and the variance of the dealer noise while the exchange is closed.
#   julia -t 12 --project=code code/open-market/PilotTradingHours.jl output/rebuilt/open-market-v1-pilot
include("Include.jl");

const OUT = output_directory(ARGS);
const L = 64;                              # rows and columns of the grid
const REGULAR = 390;                       # steps of regular hours in one day
const CLOSED = 1050;                       # steps with the exchange closed in one day
const DAYS = 5;                            # days in one run
const BLOCK = 30;                          # steps per trajectory point
const DAY = REGULAR + CLOSED;              # steps in one day
const STEPS = DAYS * DAY;                  # steps in one run
const CHANGE = DAY;                        # the entry mix changes after this step
const SEEDS = 740001:740020;               # pilot starting markets
const BASE = 19280;                        # rule of the starting traders
const NEW = 19286;                         # rule that new players bring after the change
const N = (L - 2)^2;                       # number of interior traders
const SHARES = [0.0, 0.25, 1.0];           # share of new players who bring the new rule
const ACTIVITIES = [0.0, 0.01, 0.05, 1.0]; # 0.0: no trading when closed; 1.0: no restriction
const COLUMNS = [:activity, :boundary, :seed, :share, :day, :majority_onset, :price_open, :price_close,
    :price_next_open, :price_10_after_next_open, :sell_open, :sell_close, :sell_next_open, :filled_regular,
    :filled_closed, :held_back_closed, :new_share_close, :new_share_next_open, :no_shares_close, :no_shares_next_open];

"""
    run_group(job::NamedTuple) -> NamedTuple

Run one starting market once for each share of new players who bring Rule 19286.

### Arguments
- `job`: the fields `activity`, `boundary`, and `seed`.

### Returns
- `(rows, trajectories)`: one summary row per day and one set of shortened trajectories, per share.
"""
function run_group(job::NamedTuple)::NamedTuple

    # Initialize -
    config = build_open_market_configuration(L = L, pre = CHANGE, post = STEPS - CHANGE, seed = job.seed, f = 0.20,
        h = 100.0, baseline_rule = BASE);
    rows = NamedTuple[];
    trajectories = NamedTuple[];
    reference_prices = Float64[];

    # main loop: one run per share. The first share is the control -
    for share in SHARES
        entry = build(MyEntryMix, (kind = :rules, rules = [BASE, NEW], weights = [1 - share, share]));
        settings = (refresh_rate = 1e-3, noise_volatility = 0.4, regular_steps = REGULAR, closed_steps = CLOSED,
            closed_activity = job.activity, entry = entry, entry_step = CHANGE + 1, track_rule = NEW);
        run = checked_open_run(config, settings; pre = CHANGE, boundary = job.boundary, switched = false);
        result = run.result;

        # Every run shares its history with the control up to the change -
        if share == 0.0
            reference_prices = result.prices[1:CHANGE+1];
        end
        if result.prices[1:CHANGE+1] != reference_prices
            error("a run and its control differ before the change");
        end

        # One row per day -
        onset = first_step_at_or_above(view(result.sell_fraction, CHANGE+2:STEPS+1), 0.5);
        labels = (activity = job.activity, boundary = String(job.boundary), seed = job.seed, share = share);
        all_columns = daily_rows(result, run.observer.history, labels, onset; days = DAYS, day_length = DAY,
            regular_steps = REGULAR, number_of_traders = N);
        append!(rows, all_columns);

        # Shortened trajectories -
        filled = result.executed_buys .+ result.executed_sells;
        id = string(job.activity, "|", job.boundary, "|", job.seed, "|", share);
        push!(trajectories, (id = id, price = block_means(result.prices ./ result.prices[CHANGE+1], 2, STEPS + 1, BLOCK),
            sell = block_means(result.sell_fraction, 2, STEPS + 1, BLOCK),
            filled = block_means(Float64.(filled), 1, STEPS, BLOCK)));
    end
    return (rows = rows, trajectories = trajectories);
end

# The jobs -
jobs = NamedTuple[];
for seed in SEEDS
    for boundary in (:hold, :endogenous)
        for activity in ACTIVITIES
            push!(jobs, (activity = activity, boundary = boundary, seed = seed));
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
# The summary keeps the columns named in COLUMNS, in that order -
summary = DataFrame(rows);
CSV.write(joinpath(OUT, "Trading-Hours-Summary.csv"), summary[:, COLUMNS]);
for name in (:price, :sell, :filled)
    write_trajectories(joinpath(OUT, "Trading-Hours-Trajectory-$(name).csv"), trajectories, name);
end
println("wrote ", length(jobs) * length(SHARES), " runs");
