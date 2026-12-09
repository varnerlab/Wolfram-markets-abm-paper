# Compute.jl — prices, band decisions, grid counts, and run statistics.

# ---------------------------------------------------------------------------
# Price series
# ---------------------------------------------------------------------------

"""
    compute_typical_price(df::DataFrame) -> Vector{Float64}

Compute the typical price of each bar, the mean of its high, low, and close.

### Arguments
- `df`: price bars with the columns `:High`, `:Low`, `:Close`, or the same
  names in lowercase.

### Returns
- The typical price of each bar (USD/share).
"""
function compute_typical_price(df::DataFrame)::Vector{Float64}

    # Read each column under its capitalized or its lowercase name -
    if hasproperty(df, :High)
        H = df[!, :High];
    else
        H = df[!, :high];
    end
    if hasproperty(df, :Low)
        L = df[!, :Low];
    else
        L = df[!, :low];
    end
    if hasproperty(df, :Close)
        C = df[!, :Close];
    else
        C = df[!, :close];
    end
    return (H .+ L .+ C) ./ 3.0;
end

"""
    compute_ema(x::Vector{Float64}; α::Float64) -> Vector{Float64}

Compute the exponential moving average of a series.

### Arguments
- `x`: the series.
- `α`: the learning rate. Each step moves the average a fraction `α` of the way to the new value.

### Returns
- The moving average, which starts at `x[1]`.
"""
function compute_ema(x::Vector{Float64}; α::Float64)::Vector{Float64}

    μ = similar(x);
    μ[1] = x[1];
    for t in 2:length(x)
        μ[t] = μ[t-1] + α * (x[t] - μ[t-1]);
    end
    return μ;
end

"""
    compute_ema_volatility(x::Vector{Float64}, μ::Vector{Float64}; α::Float64) -> Vector{Float64}

Compute the exponential moving average of the absolute deviation of a series
from its moving average.

### Arguments
- `x`: the series.
- `μ`: the moving average of `x`, from `compute_ema`.
- `α`: the learning rate.

### Returns
- The moving average of `|x - μ|`, which starts at zero.
"""
function compute_ema_volatility(x::Vector{Float64}, μ::Vector{Float64}; α::Float64)::Vector{Float64}

    σ = similar(x);
    σ[1] = 0.0;
    for t in 2:length(x)
        σ[t] = σ[t-1] + α * (abs(x[t] - μ[t]) - σ[t-1]);
    end
    return σ;
end

"""
    compute_band_state(P::Float64, μ::Float64, σ::Float64, k::Float64) -> Int64

Decide the intention of a technical trader from the share price and a band
around its moving average.

### Arguments
- `P`: the share price (USD/share).
- `μ`: the moving average of the share price.
- `σ`: the moving average of the absolute deviation of the share price.
- `k`: the half-width of the band, in units of `σ`.

### Returns
- Buy (`0`) if the price is below the band, Sell (`2`) if the price is above
  the band, and Hold (`1`) if the price is inside the band.
"""
function compute_band_state(P::Float64, μ::Float64, σ::Float64, k::Float64)::Int64

    lb = μ - k * σ;
    ub = μ + k * σ;
    if P < lb
        return 0;
    end
    if P > ub
        return 2;
    end
    return 1;
end

"""
    compute_price_update(P_prev::Float64, φ::Float64, λ::Float64) -> Float64

Update the share price from the net order imbalance: the new price is
`P_prev * exp(λ * φ)`.

### Arguments
- `P_prev`: the share price before the step (USD/share).
- `φ`: the net order imbalance, buys minus sells as a fraction of the traders.
- `λ`: the price impact.

### Returns
- The share price after the step (USD/share).
"""
function compute_price_update(P_prev::Float64, φ::Float64, λ::Float64)::Float64
    return P_prev * exp(λ * φ);
end

"""
    compute_log_returns(prices::Vector{Float64}) -> Vector{Float64}

Compute the log return of each step, `ln(P[t] / P[t-1])`.
"""
function compute_log_returns(prices::Vector{Float64})::Vector{Float64}
    return diff(log.(prices));
end

"""
    compute_session_log_returns(prices::Vector{Float64}, sessions::AbstractVector) -> Vector{Float64}

Compute the log returns between consecutive prices of the same session. The
return from the last price of one session to the first price of the next
session is left out.

### Arguments
- `prices`: the share prices (USD/share).
- `sessions`: the session of each price, for example its date.

### Returns
- The log returns within sessions.
"""
function compute_session_log_returns(prices::Vector{Float64}, sessions::AbstractVector)::Vector{Float64}

    if length(prices) != length(sessions)
        throw(DimensionMismatch("prices and sessions must have the same length"));
    end
    if length(prices) < 2
        return Float64[];
    end

    # Keep a return only when both of its prices belong to one session -
    returns = compute_log_returns(prices);
    same_session = sessions[2:end] .== sessions[1:end-1];
    return returns[same_session];
end

# ---------------------------------------------------------------------------
# Grid counts
# ---------------------------------------------------------------------------

"""
    compute_net_imbalance(grid::Array{Int64,2}, edge_coords::Set{Tuple{Int64,Int64}}) -> Float64

Compute the net order imbalance of the traders that are not edge traders:
the number in Buy minus the number in Sell, divided by the number of traders.

### Arguments
- `grid`: the intentions (Buy = 0, Hold = 1, Sell = 2).
- `edge_coords`: the seats of the edge traders, which are left out.

### Returns
- The net order imbalance, or zero when no trader is counted.
"""
function compute_net_imbalance(grid::Array{Int64,2}, edge_coords::Set{Tuple{Int64,Int64}})::Float64

    N_buy = 0;
    N_sell = 0;
    N_total = 0;
    nrows, ncols = size(grid);
    for r in 1:nrows
        for c in 1:ncols
            if (r, c) ∈ edge_coords
                continue;
            end
            s = grid[r, c];
            if s == 0
                N_buy += 1;
            end
            if s == 2
                N_sell += 1;
            end
            N_total += 1;
        end
    end

    if N_total > 0
        return (N_buy - N_sell) / N_total;
    end
    return 0.0;
end

"""
    compute_interior_imbalance(grid::Array{Int64,2}) -> Float64

Compute the net order imbalance of the interior traders: the number in Buy
minus the number in Sell, divided by the number of interior traders. The first
and last rows and columns are left out.
"""
function compute_interior_imbalance(grid::Array{Int64,2})::Float64

    nrows, ncols = size(grid);
    N_buy = 0;
    N_sell = 0;
    for r in 2:nrows-1
        for c in 2:ncols-1
            s = grid[r, c];
            if s == 0
                N_buy += 1;
            end
            if s == 2
                N_sell += 1;
            end
        end
    end

    N_int = (nrows - 2) * (ncols - 2);
    if N_int > 0
        return (N_buy - N_sell) / N_int;
    end
    return 0.0;
end

"""
    compute_interior_fractions(grid::Array{Int64,2}) -> Tuple{Float64,Float64,Float64}

Compute the fractions of the interior traders in Buy, Hold, and Sell. The first
and last rows and columns are left out.

### Returns
- The tuple `(buy, hold, sell)`.
"""
function compute_interior_fractions(grid::Array{Int64,2})::Tuple{Float64,Float64,Float64}

    nrows, ncols = size(grid);
    n = zeros(Int64, 3);
    for r in 2:nrows-1
        for c in 2:ncols-1
            n[grid[r, c] + 1] += 1;
        end
    end

    N_int = (nrows - 2) * (ncols - 2);
    if N_int > 0
        return (n[1] / N_int, n[2] / N_int, n[3] / N_int);
    end
    return (0.0, 0.0, 0.0);
end

"""
    compute_desired_order(state::Int64) -> Int64

Turn an intention into an order for one share.

### Returns
- `+1` (buy one share) for Buy (`0`), `-1` (sell one share) for Sell (`2`),
  and `0` (no order) for Hold (`1`). A trader places this order at every step
  that it stays in the intention.
"""
function compute_desired_order(state::Int64)::Int64

    if state == 0
        return 1;
    end
    if state == 2
        return -1;
    end
    return 0;
end

"""
    compute_book_totals(books::MyAgentBooks, edge_coordinates::Vector{Tuple{Int64,Int64}}) -> Tuple{Float64,Int64}

Add up the cash and the shares of all traders: the interior traders and the
technical traders along the edge. Seats on the edge without a trader are left out.

### Returns
- The tuple `(cash, shares)`.
"""
function compute_book_totals(books::MyAgentBooks, edge_coordinates::Vector{Tuple{Int64,Int64}})::Tuple{Float64,Int64}

    nrows, ncols = size(books.cash);
    cash = 0.0;
    shares = 0;
    for r in 2:nrows-1
        for c in 2:ncols-1
            cash += books.cash[r, c];
            shares += books.shares[r, c];
        end
    end
    for coordinate in edge_coordinates
        r = coordinate[1];
        c = coordinate[2];
        cash += books.cash[r, c];
        shares += books.shares[r, c];
    end
    return (cash, shares);
end

# ---------------------------------------------------------------------------
# Run statistics
# ---------------------------------------------------------------------------

"""
    compute_crash_sizes(frames::Dict{Int64, Array{Int64,2}}; threshold::Float64 = 0.5) -> Vector{Int64}

Find the runs of consecutive stored grids in which the Sell fraction is at
least `threshold`, and return the length of each run.

### Arguments
- `frames`: stored grids, by step index.
- `threshold = 0.5`: the Sell fraction that counts as a Sell majority.

### Returns
- The length of each run, in stored grids. A run still open at the last grid is counted.
"""
function compute_crash_sizes(frames::Dict{Int64, Array{Int64,2}}; threshold::Float64 = 0.5)::Vector{Int64}

    # Initialize -
    steps = sort(collect(keys(frames)));
    N = prod(size(frames[steps[1]]));
    in_crash = false;
    duration = 0;
    sizes = Int64[];

    # main loop: walk through the stored grids in time order -
    for t in steps

        # Sell fraction of this grid -
        number_of_sellers = 0;
        for s in frames[t]
            if s == 2
                number_of_sellers += 1;
            end
        end
        f_sell = number_of_sellers / N;

        if f_sell >= threshold
            in_crash = true;
            duration += 1;
        else
            if in_crash == true
                push!(sizes, duration);
                duration = 0;
            end
            in_crash = false;
        end
    end

    # Close a run that is still open at the last grid -
    if in_crash == true
        push!(sizes, duration);
    end
    return sizes;
end

"""
    compute_crash_statistics(sell_fraction::Vector{Float64}; threshold::Float64 = 0.5) -> NamedTuple

Summarize the Sell majorities of one run from the Sell fraction at every step.

### Arguments
- `sell_fraction`: the Sell fraction at every step.
- `threshold = 0.5`: the Sell fraction that counts as a Sell majority.

### Returns
- A named tuple with `frequency`, the fraction of steps at or above the
  threshold; `n_crashes`, the number of runs of consecutive steps at or above
  the threshold; and `durations`, the length of each run in steps. A run still
  open at the last step is counted.
"""
function compute_crash_statistics(sell_fraction::Vector{Float64};
    threshold::Float64 = 0.5)::NamedTuple{(:frequency, :n_crashes, :durations), Tuple{Float64, Int64, Vector{Int64}}}

    # Lengths of the runs at or above the threshold, and the number of such steps -
    durations = Int64[];
    duration = 0;
    steps_above = 0;
    for s in sell_fraction
        if s ≥ threshold
            steps_above += 1;
            duration += 1;
        elseif duration > 0
            push!(durations, duration);
            duration = 0;
        end
    end
    if duration > 0
        push!(durations, duration);
    end

    frequency = 0.0;
    if !isempty(sell_fraction)
        frequency = steps_above / length(sell_fraction);
    end
    return (frequency = frequency, n_crashes = length(durations), durations = durations);
end

"""
    compute_max_drawdown(prices::Vector{Float64}) -> Float64

Compute the largest fall of the share price from an earlier peak, as a fraction
of that peak.

### Returns
- The largest value of `1 - P[t] / max(P[1], ..., P[t])`. Zero for a price that never falls.
"""
function compute_max_drawdown(prices::Vector{Float64})::Float64

    if isempty(prices)
        return 0.0;
    end

    peak = prices[1];
    dd = 0.0;
    for p in prices
        peak = max(peak, p);
        dd = max(dd, 1.0 - p / peak);
    end
    return dd;
end

"""
    compute_sign_crossings(x::Vector{Float64}) -> Int64

Count how many times a series changes sign. Zeros are skipped: a change is
counted when a nonzero value has the opposite sign of the previous nonzero value.
"""
function compute_sign_crossings(x::Vector{Float64})::Int64

    last = 0;
    n = 0;
    for v in x

        # Sign of this value -
        s = 0;
        if v > 0.0
            s = 1;
        elseif v < 0.0
            s = -1;
        end
        if s == 0
            continue;
        end

        if last != 0 && s != last
            n += 1;
        end
        last = s;
    end
    return n;
end

"""
    compute_run_metrics(result::MyModelBSimulationResult) -> NamedTuple

Reduce one run to a row of summary numbers.

### Arguments
- `result`: the output of `simulate`.

### Returns
- A named tuple with the standard deviation and kurtosis of the log returns,
  the lag-one autocorrelation of the absolute log returns, the Sell-majority
  statistics, the largest price fall, the lowest and highest price, the number
  of sign changes of the net order imbalance, the number of intention changes
  of the edge traders, the fractions of buys and sells that the traders could
  not afford, and the final cash and shares. A run whose price never moves
  reports `NaN` for the kurtosis and the autocorrelation.
"""
function compute_run_metrics(result::MyModelBSimulationResult)::NamedTuple

    r = result.log_returns;
    σr = std(r);
    crash = compute_crash_statistics(result.sell_fraction);
    d = crash.durations;
    supp_b = sum(result.suppressed_buys);
    supp_s = sum(result.suppressed_sells);
    exec_b = sum(result.executed_buys);
    exec_s = sum(result.executed_sells);

    # A price that never moves has no kurtosis and no autocorrelation -
    return_kurtosis = NaN;
    volclust_ac1 = NaN;
    if σr != 0.0
        return_kurtosis = kurtosis(r);
        volclust_ac1 = autocor(abs.(r), [1])[1];
    end

    # Mean and longest Sell majority -
    crash_mean_duration = 0.0;
    crash_max_duration = 0;
    if !isempty(d)
        crash_mean_duration = mean(d);
        crash_max_duration = maximum(d);
    end

    return (
        return_std               = σr,
        return_kurtosis          = return_kurtosis,
        volclust_ac1             = volclust_ac1,
        crash_frequency          = crash.frequency,
        n_crashes                = crash.n_crashes,
        crash_mean_duration      = crash_mean_duration,
        crash_max_duration       = crash_max_duration,
        max_drawdown             = compute_max_drawdown(result.prices),
        price_min                = minimum(result.prices),
        price_max                = maximum(result.prices),
        phi_zero_crossings       = compute_sign_crossings(result.net_imbalance),
        edge_switches            = result.edge_switches,
        suppressed_buy_fraction  = supp_b / max(1, exec_b + supp_b),
        suppressed_sell_fraction = supp_s / max(1, exec_s + supp_s),
        final_total_cash         = result.total_cash[end],
        final_total_shares       = result.total_shares[end],
    );
end

# Thresholds of the regime labels below. They are labeling conveniences.
const _REGIME_CRASH_FREQ = 0.01; # at least 1% of steps in a Sell majority -> :crash_prone
const _REGIME_OSC_XINGS  = 20;   # at least this many sign changes of the imbalance -> :oscillatory
const _REGIME_RANGE_FRAC = 0.10; # price range below this fraction of P0 -> :plateau

"""
    classify_regime(m::NamedTuple, P0::Float64) -> Symbol

Label one run from its summary numbers. The checks run in this order: `:inert`
(the price never moves), `:crash_prone`, `:oscillatory`, `:plateau`, and
otherwise `:drift`.

### Arguments
- `m`: the summary numbers, from `compute_run_metrics`.
- `P0`: the starting share price (USD/share).

### Returns
- The label of the run.
"""
function classify_regime(m::NamedTuple, P0::Float64)::Symbol

    if m.return_std == 0.0
        return :inert;
    end
    if m.crash_frequency ≥ _REGIME_CRASH_FREQ
        return :crash_prone;
    end
    if m.phi_zero_crossings ≥ _REGIME_OSC_XINGS
        return :oscillatory;
    end
    if (m.price_max - m.price_min) / P0 < _REGIME_RANGE_FRAC
        return :plateau;
    end
    return :drift;
end
