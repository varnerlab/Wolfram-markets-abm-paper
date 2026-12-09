# PilotBaseModel.jl — exploratory: the manuscript's two headline comparisons
# (switched fraction and dealer depth) in three base models: the closed market
# of the manuscript, the closed market with dealer noise, and the open market
# with dealer noise.
#   julia -t 12 --project=code code/open-market/PilotBaseModel.jl output/rebuilt/open-market-v1-pilot
include("Include.jl");

const OUT = output_directory(ARGS);
const L = 64;                    # rows and columns of the grid
const PRE = 1000;                # steps before the rule switch
const POST = 3000;               # steps after the rule switch
const LATE = 500;                # steps in the late window
const SEEDS = 740001:740020;     # pilot starting markets
const MODELS = [
    (name = "closed", refresh = 0.0, noise = 0.0),
    (name = "closed+noise", refresh = 0.0, noise = 0.4),
    (name = "open+noise", refresh = 1e-3, noise = 0.4),
];
const FRACTIONS = [0.05, 0.10, 0.125, 0.15, 0.175, 0.18, 0.20, 0.25, 0.35, 0.50];

"""
    run_pair(job::NamedTuple) -> Vector{NamedTuple}

Run one starting market twice, with the rule switch and without it.

### Arguments
- `job`: a base model with the fields `boundary`, `seed`, `f`, and `h` added.

### Returns
- Two summary rows: the switched market and its control.
"""
function run_pair(job::NamedTuple)::Vector{NamedTuple}

    # Initialize -
    config = build_open_market_configuration(L = L, pre = PRE, post = POST, seed = job.seed, f = job.f, h = job.h);
    settings = (refresh_rate = job.refresh, noise_volatility = job.noise);
    rows = NamedTuple[];
    steps = PRE + POST;
    before = PRE-LATE+1:PRE;
    late = steps-LATE+1:steps;
    state_before = PRE-LATE+2:PRE+1;
    state_late = steps-LATE+2:steps+1;

    # main loop: the switched market, then its control -
    for (role, switched) in (("switch", true), ("control", false))
        run = checked_open_run(config, settings; pre = PRE, boundary = job.boundary, switched = switched);
        result = run.result;
        history = run.observer.history;
        filled = result.executed_buys .+ result.executed_sells;
        onset = first_step_at_or_above(view(result.sell_fraction, PRE+2:steps+1), 0.5);
        push!(rows, (model = job.name, boundary = String(job.boundary), seed = job.seed, f = job.f, h = job.h, role = role,
            majority = (onset > 0), onset = onset,
            buy_before = mean(view(result.buy_fraction, state_before)),
            sell_before = mean(view(result.sell_fraction, state_before)),
            sell_late = mean(view(result.sell_fraction, state_late)),
            max_drawdown = compute_max_drawdown(result.prices[PRE+1:end]),
            price_at_switch = result.prices[PRE+1], price_ratio = result.prices[end] / result.prices[PRE+1],
            filled_before = mean(view(filled, before)), filled_late = mean(view(filled, late)),
            cash_below_price_before = mean(view(history, before, 7)),
            no_shares_late = mean(view(history, late, 6))));
    end
    return rows;
end

# The jobs: ten fractions at depth 100, then two shallow depths at fraction 0.20 -
jobs = NamedTuple[];
for model in MODELS
    for boundary in (:hold, :endogenous)
        for seed in SEEDS
            for f in FRACTIONS
                push!(jobs, merge(model, (boundary = boundary, seed = seed, f = f, h = 100.0)));
            end
            for h in (0.1, 1.0)
                push!(jobs, merge(model, (boundary = boundary, seed = seed, f = 0.20, h = h)));
            end
        end
    end
end

# main: run the jobs on all threads -
results = Vector{Any}(undef, length(jobs));
Threads.@threads :dynamic for i in eachindex(jobs)
    results[i] = run_pair(jobs[i]);
end

# Collect the rows in job order, and write them -
rows = NamedTuple[];
for result in results
    append!(rows, result);
end
CSV.write(joinpath(OUT, "Base-Model-Sweep.csv"), DataFrame(rows));
println("wrote ", length(rows), " runs");
