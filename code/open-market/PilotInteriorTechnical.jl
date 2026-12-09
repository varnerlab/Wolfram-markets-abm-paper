# PilotInteriorTechnical.jl — exploratory test of technical traders inside the
# grid, in closed and open markets. A fraction `rho` of the interior traders
# follows the band rule, in addition to the technical traders along the edge.
# The open market has 0.1% turnover and dealer noise; the closed market has neither.
#   julia -t 12 --project=code code/open-market/PilotInteriorTechnical.jl output/rebuilt/open-market-v1-pilot
include("Include.jl");

const OUT = output_directory(ARGS);
const SEEDS = 740001:740020;                          # pilot starting markets
const PRE = 1000;                                     # steps before the rule switch
const POST = 3000;                                    # steps after the rule switch
const L = 64;                                         # rows and columns of the grid
const LATE = 500;                                     # steps in the late window
const FRACTIONS = [0.20, 0.25, 0.30, 0.35, 0.40, 0.50]; # fraction of interior traders given the switch rule
const RHOS = [0.0, 0.025, 0.05];                      # fraction of interior traders who are technical traders

"""
    technical_fraction_in_state(frame::Matrix{Int64}, cells::Vector{Tuple{Int64,Int64}}, state::Int64) -> Float64

The fraction of the technical traders inside the grid who hold one intention.

### Arguments
- `frame`: the grid of intentions at one step.
- `cells`: the seats of the technical traders inside the grid.
- `state`: the intention to count (Buy = 0, Hold = 1, Sell = 2).

### Returns
- The fraction, or `NaN` if there are no technical traders inside the grid.
"""
function technical_fraction_in_state(frame::Matrix{Int64}, cells::Vector{Tuple{Int64,Int64}}, state::Int64)::Float64
    if length(cells) == 0
        return NaN;
    end
    number_in_state = 0;
    for (row, col) in cells
        if frame[row, col] == state
            number_in_state += 1;
        end
    end
    return number_in_state / length(cells);
end

"""
    run_one(job::NamedTuple) -> NamedTuple

Run one market and summarize it.

### Arguments
- `job`: the fields `seed`, `f`, `rho`, `boundary`, `open`, and `switched`.

### Returns
- One summary row.
"""
function run_one(job::NamedTuple)::NamedTuple

    # The open market has turnover and dealer noise; the closed market has neither -
    config = build_open_market_configuration(L = L, pre = PRE, post = POST, seed = job.seed, f = job.f, h = 100.0);
    settings = (interior_technical_fraction = job.rho,);
    market = "closed";
    if job.open == true
        settings = (interior_technical_fraction = job.rho, refresh_rate = 1e-3, noise_volatility = 0.4);
        market = "open";
    end

    # Run the market, saving the grid halfway and at the end -
    steps = PRE + POST;
    middle = PRE + 1500;
    run = checked_open_run(config, settings; pre = PRE, boundary = job.boundary, switched = job.switched,
        snapshot_steps = [PRE, middle, steps]);
    result = run.result;
    history = run.observer.history;

    # Summarize -
    cells = _interior_technical_cells(config, job.rho);
    onset = first_step_at_or_above(view(result.sell_fraction, PRE+2:steps+1), 0.5);
    filled = result.executed_buys .+ result.executed_sells;
    late = steps-LATE+1:steps;
    state_late = steps-LATE+2:steps+1;
    return (seed = job.seed, f = job.f, rho = job.rho, boundary = String(job.boundary), market = market,
        switched = job.switched, onset = onset,
        sell_late = mean(view(result.sell_fraction, state_late)), buy_late = mean(view(result.buy_fraction, state_late)),
        price_ratio = result.prices[end] / result.prices[PRE+1],
        price_min = minimum(view(result.prices, PRE+1:steps+1)) / result.prices[PRE+1],
        filled_late = mean(view(filled, late)), no_shares_late = mean(view(history, late, 6)),
        tech_buy_mid = technical_fraction_in_state(result.frames[middle], cells, 0),
        tech_sell_mid = technical_fraction_in_state(result.frames[middle], cells, 2),
        tech_buy_end = technical_fraction_in_state(result.frames[steps], cells, 0),
        tech_sell_end = technical_fraction_in_state(result.frames[steps], cells, 2));
end

# The switched markets -
jobs = NamedTuple[];
for open in (false, true)
    for boundary in (:hold, :endogenous)
        for rho in RHOS
            for f in FRACTIONS
                for seed in SEEDS
                    push!(jobs, (seed = seed, f = f, rho = rho, boundary = boundary, open = open, switched = true));
                end
            end
        end
    end
end

# The controls. A control does not depend on the fraction, so it runs once per condition -
for open in (false, true)
    for boundary in (:hold, :endogenous)
        for rho in RHOS
            for seed in SEEDS
                push!(jobs, (seed = seed, f = 0.20, rho = rho, boundary = boundary, open = open, switched = false));
            end
        end
    end
end

# main: run the jobs on all threads -
rows = Vector{Any}(undef, length(jobs));
Threads.@threads :dynamic for i in eachindex(jobs)
    rows[i] = run_one(jobs[i]);
end
CSV.write(joinpath(OUT, "Interior-Technical-Summary.csv"), DataFrame(rows));
println("wrote ", length(jobs), " runs");
