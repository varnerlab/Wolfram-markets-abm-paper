# Support.jl — helpers that the pilot scripts in this folder share.

"""
    block_means(x::AbstractVector, first::Int64, last::Int64, block::Int64) -> Vector{Float64}

Average a series over consecutive blocks of steps, to shorten a trajectory.

### Arguments
- `x`: the series.
- `first`: index of the first entry to use.
- `last`: index of the last entry to use.
- `block`: number of entries in one block. The last block can be shorter.

### Returns
- One mean per block.
"""
function block_means(x::AbstractVector, first::Int64, last::Int64, block::Int64)::Vector{Float64}

    # Initialize -
    means = Float64[];

    # main loop: one mean per block -
    for start in first:block:last
        stop = min(start + block - 1, last);
        push!(means, mean(view(x, start:stop)));
    end
    return means;
end

"""
    first_step_at_or_above(x::AbstractVector, level::Float64) -> Int64

Find the first entry of a series that reaches a level.

### Arguments
- `x`: the series.
- `level`: the level to reach.

### Returns
- The index of the first entry with `x[i] >= level`, or `-1` if no entry reaches the level.
"""
function first_step_at_or_above(x::AbstractVector, level::Float64)::Int64
    for i in eachindex(x)
        if x[i] >= level
            return i;
        end
    end
    return -1;
end

"""
    write_trajectories(path::String, trajectories::Vector, name::Symbol)

Write one trajectory per line to a text file.

### Arguments
- `path`: the file to write.
- `trajectories`: named tuples. Each has the field `id` and a vector in the field `name`.
- `name`: the field to write.

### Returns
- `nothing`. Each line holds the id and then the values, rounded to seven
  significant digits and separated by commas.
"""
function write_trajectories(path::String, trajectories::Vector, name::Symbol)
    io = open(path, "w");
    for trajectory in trajectories
        values = round.(getfield(trajectory, name); sigdigits = 7);
        println(io, trajectory.id, ",", join(values, ","));
    end
    close(io);
    return nothing;
end

"""
    output_directory(arguments::Vector{String}) -> String

Read the output directory from the command line and create it.

### Arguments
- `arguments`: the command-line arguments, `ARGS`. The first is the output directory.

### Returns
- The absolute path of the output directory.
"""
function output_directory(arguments::Vector{String})::String
    if length(arguments) != 1
        error("provide the output directory");
    end
    path = abspath(arguments[1]);
    mkpath(path);
    return path;
end

"""
    daily_rows(result, history, labels::NamedTuple, onset::Int64; days, day_length, regular_steps, number_of_traders) -> Vector{NamedTuple}

Summarize one run of a market with trading hours, one row per day.

### Arguments
- `result`: the simulation result.
- `history`: the records of the open market, one row per step.
- `labels`: the fields that identify the run. They start every row.
- `onset`: the first step after the change with a Sell majority, or `-1`.
- `days`: number of days in the run.
- `day_length`: steps in one day.
- `regular_steps`: steps of regular hours in one day.
- `number_of_traders`: number of interior traders.

### Returns
- One row per day with the share price and the Sell fraction at the open, at
  the close, and at the next open, the price ten steps after the next open, and
  the filled orders per step in regular hours and while the exchange is closed.
"""
function daily_rows(result::MyModelBSimulationResult, history::Matrix{Float64}, labels::NamedTuple, onset::Int64;
    days::Int64, day_length::Int64, regular_steps::Int64, number_of_traders::Int64)::Vector{NamedTuple}

    # Initialize -
    rows = NamedTuple[];
    filled = result.executed_buys .+ result.executed_sells;
    squares = result.log_returns .^ 2;

    # main loop: one row per day -
    for day in 1:days

        # The last step before the open, the last regular step, and the last step of the day -
        open_step = (day - 1) * day_length;
        close_step = open_step + regular_steps;
        next_open_step = open_step + day_length;

        # The price ten steps after the next open; the last day has no next day -
        price_10_after_next_open = NaN;
        if day < days
            price_10_after_next_open = result.prices[next_open_step+11];
        end

        row = merge(labels, (day = day, majority_onset = onset,
            price_open = result.prices[open_step+1], price_close = result.prices[close_step+1],
            price_next_open = result.prices[next_open_step+1],
            price_10_after_next_open = price_10_after_next_open,
            sell_open = result.sell_fraction[open_step+1], sell_close = result.sell_fraction[close_step+1],
            sell_next_open = result.sell_fraction[next_open_step+1],
            sell_max_closed = maximum(view(result.sell_fraction, close_step+2:next_open_step+1)),
            squared_returns_regular = sum(view(squares, open_step+1:close_step)),
            squared_returns_closed = sum(view(squares, close_step+1:next_open_step)),
            filled_regular = mean(view(filled, open_step+1:close_step)),
            filled_closed = mean(view(filled, close_step+1:next_open_step)),
            held_back_closed = mean(view(history, close_step+1:next_open_step, 12)),
            new_share_close = history[close_step, 10] / number_of_traders,
            new_share_next_open = history[next_open_step, 10] / number_of_traders,
            no_shares_close = history[close_step, 6], no_shares_next_open = history[next_open_step, 6]));
        push!(rows, row);
    end
    return rows;
end
