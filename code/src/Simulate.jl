# Simulate.jl — the simulators and the functions that they share.
#
# Model A: the edge traders read a price series from outside the model.
# Model B: the orders of the traders set the share price.

# Reserve clearing: one execution price per step against the dealer's reserves.
include(joinpath(@__DIR__, "ReserveClearing.jl"));

# ---------------------------------------------------------------------------
# The grid
# ---------------------------------------------------------------------------

"""
    _ca_step(grid::Array{Int64,2}, world, agents, rule_major) -> Array{Int64,2}

Update the intention of every interior trader once.

### Arguments
- `grid`: the current intentions (Buy = 0, Hold = 1, Sell = 2).
- `world`, `agents`: the grid world and the traders, or `nothing` for both when
  every trader uses `rule_major`.
- `rule_major`: the rule of most traders.

### Returns
- The next grid. Each interior trader sums the intentions of its left, right,
  upper, and lower neighbors on the current grid, and its rule gives its next
  intention for that sum. The first and last rows and columns are copied.
"""
function _ca_step(grid::Array{Int64,2}, world, agents, rule_major)::Array{Int64,2}

    if rule_major.radius != 4
        error("the direct CA step requires a four-neighbor totalistic rule");
    end
    nrows, ncols = size(grid);
    next = copy(grid);

    if isnothing(world)

        # Every trader uses the same rule -
        decision = rule_major.rule;
        for r in 2:nrows-1
            for c in 2:ncols-1
                configuration = grid[r, c - 1] + grid[r, c + 1] + grid[r - 1, c] + grid[r + 1, c];
                next[r, c] = decision[configuration];
            end
        end
    else

        # Each trader uses its own rule. Seats are numbered row by row -
        for r in 2:nrows-1
            for c in 2:ncols-1
                agent_index = (r - 1) * ncols + c;
                decision = agents[agent_index].rule.rule;
                configuration = grid[r, c - 1] + grid[r, c + 1] + grid[r - 1, c] + grid[r + 1, c];
                next[r, c] = decision[configuration];
            end
        end
    end
    return next;
end

"""
    _set_edge_states!(grid::Array{Int64,2}, edge_coords::Set{Tuple{Int64,Int64}}, state::Int64)

Write one intention into every seat in `edge_coords`.
"""
function _set_edge_states!(grid::Array{Int64,2}, edge_coords::Set{Tuple{Int64,Int64}}, state::Int64)
    for coordinate in edge_coords
        grid[coordinate[1], coordinate[2]] = state;
    end
    return nothing;
end

"""
    _set_edge_states!(grid::Array{Int64,2}, edge_coordinates::Vector{Tuple{Int64,Int64}}, states::Vector{Int64})

Write the intention `states[i]` into the seat `edge_coordinates[i]`.
"""
function _set_edge_states!(grid::Array{Int64,2}, edge_coordinates::Vector{Tuple{Int64,Int64}},
    states::Vector{Int64})
    for i in eachindex(edge_coordinates)
        coordinate = edge_coordinates[i];
        grid[coordinate[1], coordinate[2]] = states[i];
    end
    return nothing;
end

"""
    _counted_interior_fractions(grid::Array{Int64,2}, excluded::BitMatrix) -> Tuple{Float64,Float64,Float64}

Compute the fractions of interior traders in Buy, Hold, and Sell, leaving out
the seats marked in `excluded`.
"""
function _counted_interior_fractions(grid::Array{Int64,2}, excluded::BitMatrix)::Tuple{Float64,Float64,Float64}

    nrows, ncols = size(grid);
    n = zeros(Int64, 3);
    N = 0;
    for r in 2:nrows-1
        for c in 2:ncols-1
            if excluded[r, c] == true
                continue;
            end
            n[grid[r, c] + 1] += 1;
            N += 1;
        end
    end

    if N > 0
        return (n[1] / N, n[2] / N, n[3] / N);
    end
    return (0.0, 0.0, 0.0);
end

"""
    _market_fractions(grid::Array{Int64,2}, technical_cell::BitMatrix, n_technical::Int64)
        -> Tuple{Float64,Float64,Float64}

Compute the fractions of interior traders in Buy, Hold, and Sell. Technical
traders inside the grid are not counted.
"""
function _market_fractions(grid::Array{Int64,2}, technical_cell::BitMatrix,
    n_technical::Int64)::Tuple{Float64,Float64,Float64}

    if n_technical == 0
        return compute_interior_fractions(grid);
    end
    return _counted_interior_fractions(grid, technical_cell);
end

"""
    _snapshot_steps(snapshot_steps::Union{Nothing, Vector{Int64}}, steps::Int64) -> Set{Int64}

Return the steps at which the grid is stored. Without a request, eight steps
are spread evenly on a log scale between step `1` and step `steps`.
"""
function _snapshot_steps(snapshot_steps::Union{Nothing, Vector{Int64}}, steps::Int64)::Set{Int64}

    if !isnothing(snapshot_steps)
        return Set{Int64}(snapshot_steps);
    end
    log_spaced = exp.(range(log(1), log(steps), length = 8));
    return Set{Int64}(unique(round.(Int, log_spaced)));
end

# ---------------------------------------------------------------------------
# Scores from a seed, with no random number generator
# ---------------------------------------------------------------------------
#
# These functions turn a seed and a few integers into a number that looks
# random. A run and its control compute the same numbers at the same step and
# seat, and no draw is taken from the generator that sets up the market.

"""
    _splitmix64(x::UInt64) -> UInt64

Mix the bits of `x` (the SplitMix64 finalizer).
"""
function _splitmix64(x::UInt64)::UInt64
    z = x + 0x9e3779b97f4a7c15;
    z = xor(z, z >> 30) * 0xbf58476d1ce4e5b9;
    z = xor(z, z >> 27) * 0x94d049bb133111eb;
    return xor(z, z >> 31);
end

"""
    _rationing_score(seed::Int64, step::Int64, agent_id::Int64, side::Int64) -> UInt64

The score that orders the traders when only some orders can be filled. It
depends on the seed, the step, the trader, and the side (`1` buy, `-1` sell).
"""
function _rationing_score(seed::Int64, step::Int64, agent_id::Int64, side::Int64)::UInt64
    x = reinterpret(UInt64, seed);
    x = xor(x, UInt64(step) * 0xd2b74407b1ce6e93);
    x = xor(x, UInt64(agent_id) * 0xca5a826395121157);
    if side == 1
        x = xor(x, 0x6a09e667f3bcc909);
    else
        x = xor(x, 0xbb67ae8584caa73b);
    end
    return _splitmix64(x);
end

"""
    _placement_score(seed::Int64, agent_id::Int64) -> UInt64

The score that places the technical traders inside the grid. It depends on the
seed and the seat.
"""
function _placement_score(seed::Int64, agent_id::Int64)::UInt64
    x = reinterpret(UInt64, seed);
    x = xor(x, UInt64(agent_id) * 0xca5a826395121157);
    x = xor(x, 0xa54ff53a5f1d36f1);
    return _splitmix64(x);
end

"""
    _revision_uniform(seed::Int64, step::Int64, agent_id::Int64) -> Float64

A number between 0 and 1 that decides whether a trader updates its intention
at a step. It depends on the seed, the step, and the trader.
"""
function _revision_uniform(seed::Int64, step::Int64, agent_id::Int64)::Float64
    x = reinterpret(UInt64, seed);
    x = xor(x, UInt64(step) * 0xd2b74407b1ce6e93);
    x = xor(x, UInt64(agent_id) * 0xca5a826395121157);
    x = xor(x, 0x3c6ef372fe94f82b);
    return (_splitmix64(x) >> 11) * 2.0^-53;
end

"""
    _keep_unrevised!(next::Array{Int64,2}, previous::Array{Int64,2}, seed::Int64, step::Int64,
        probability::Float64) -> Array{Int64,2}

Let each interior trader take its new intention with `probability`, and keep
its previous intention otherwise.

### Arguments
- `next`: the grid after the update. Changed in place.
- `previous`: the grid before the update.
- `seed`, `step`: the seed of the run and the step.
- `probability`: the probability that a trader takes its new intention.

### Returns
- `next`.
"""
function _keep_unrevised!(next::Array{Int64,2}, previous::Array{Int64,2}, seed::Int64, step::Int64,
    probability::Float64)::Array{Int64,2}

    nrows, ncols = size(next);
    linear = LinearIndices(next);
    for c in 2:ncols-1
        for r in 2:nrows-1
            u = _revision_uniform(seed, step, Int64(linear[r, c]));
            if !(u < probability)
                next[r, c] = previous[r, c];
            end
        end
    end
    return next;
end

# ---------------------------------------------------------------------------
# Orders
# ---------------------------------------------------------------------------

"""
    _try_execute!(books::MyAgentBooks, r::Int64, c::Int64, order::Int64, P::Float64,
        cost_basis_rule::Bool) -> Bool

Fill the order of the trader at `(r, c)` at the price `P` if the trader can
afford it, and say whether the order was filled.

A buy needs cash of at least `P`. A sell needs at least one share, and with the
cost-basis rule a price above the trader's average cost.
"""
function _try_execute!(books::MyAgentBooks, r::Int64, c::Int64, order::Int64, P::Float64,
    cost_basis_rule::Bool)::Bool

    if order == 1
        if !(books.cash[r, c] ≥ P)
            return false;
        end
        s_old = books.shares[r, c];
        books.avg_cost[r, c] = (books.avg_cost[r, c] * s_old + P) / (s_old + 1);
        books.shares[r, c] = s_old + 1;
        books.cash[r, c] -= P;
        return true;
    elseif order == -1
        if !(books.shares[r, c] ≥ 1)
            return false;
        end
        if cost_basis_rule == true && !(P > books.avg_cost[r, c])
            return false;
        end
        books.shares[r, c] -= 1;
        books.cash[r, c] += P;
        return true;
    end
    return false;
end

"""
    _agent_order_is_eligible(books::MyAgentBooks, r::Int64, c::Int64, order::Int64, P::Float64,
        cost_basis_rule::Bool) -> Bool

Say whether the trader at `(r, c)` can afford its order at the price `P`.

A buy needs cash of at least `P`. A sell needs at least one share, and with the
cost-basis rule a price above the trader's average cost.
"""
function _agent_order_is_eligible(books::MyAgentBooks, r::Int64, c::Int64, order::Int64, P::Float64,
    cost_basis_rule::Bool)::Bool

    if order == 1
        return books.cash[r, c] ≥ P;
    elseif order == -1
        if !(books.shares[r, c] ≥ 1)
            return false;
        end
        if cost_basis_rule == true && !(P > books.avg_cost[r, c])
            return false;
        end
        return true;
    end
    return false;
end

"""
    _settle_agent_order!(books::MyAgentBooks, r::Int64, c::Int64, order::Int64, P::Float64)

Move the cash and the share of a filled order of the trader at `(r, c)`. A buy
(`order = 1`) also updates the trader's average cost.
"""
function _settle_agent_order!(books::MyAgentBooks, r::Int64, c::Int64, order::Int64, P::Float64)::Nothing

    if order == 1
        s_old = books.shares[r, c];
        books.avg_cost[r, c] = (books.avg_cost[r, c] * s_old + P) / (s_old + 1);
        books.shares[r, c] = s_old + 1;
        books.cash[r, c] -= P;
    elseif order == -1
        books.shares[r, c] -= 1;
        books.cash[r, c] += P;
    else
        throw(ArgumentError("cannot settle Hold order"));
    end
    return nothing;
end

"""
    _rank_for_rationing!(candidates::Vector{NTuple{3,Int64}}, seed::Int64, step::Int64, side::Int64)
        -> Vector{NTuple{3,Int64}}

Put the traders in the order in which their orders are filled when only some
orders can be filled.

### Arguments
- `candidates`: the traders, each as `(row, col, linear index)`. Reordered in place.
- `seed`, `step`: the seed of the run and the step.
- `side`: `1` for buys, `-1` for sells.

### Returns
- `candidates`, sorted by `_rationing_score`. The order changes from step to
  step, and a run and its control use the same order.
"""
function _rank_for_rationing!(candidates::Vector{NTuple{3,Int64}}, seed::Int64, step::Int64,
    side::Int64)::Vector{NTuple{3,Int64}}

    # Score every trader. The linear index breaks ties -
    scores = Vector{Tuple{UInt64,Int64}}(undef, length(candidates));
    for i in eachindex(candidates)
        id = candidates[i][3];
        scores[i] = (_rationing_score(seed, step, id, side), id);
    end

    # Reorder the traders by score -
    order = sortperm(scores);
    ranked = candidates[order];
    for i in eachindex(candidates)
        candidates[i] = ranked[i];
    end
    return candidates;
end

"""
    _screen_order!(buyers, sellers, trace, books, linear, r, c, state, P, cost_basis_rule) -> Int64

Add the order of the trader at `(r, c)` to the buyers or the sellers if the
trader can afford it at the price `P`.

### Returns
- `0` when the trader places no order or can afford its order, `1` when the
  trader cannot afford its buy, and `-1` when the trader cannot make its sell.
"""
function _screen_order!(buyers::Vector{NTuple{3,Int64}}, sellers::Vector{NTuple{3,Int64}},
    trace::Union{Nothing,MyOrderTrace}, books::MyAgentBooks, linear::LinearIndices,
    r::Int64, c::Int64, state::Int64, P::Float64, cost_basis_rule::Bool)::Int64

    order = compute_desired_order(state);
    if !isnothing(trace)
        trace.desired[r, c] = order;
    end
    if order == 0
        return 0;
    end
    if _agent_order_is_eligible(books, r, c, order, P, cost_basis_rule) == false
        return order;
    end

    if !isnothing(trace)
        trace.eligible[r, c] = order;
    end
    candidate = (Int64(r), Int64(c), Int64(linear[r, c]));
    if order == 1
        push!(buyers, candidate);
    else
        push!(sellers, candidate);
    end
    return 0;
end

"""
    execute_orders!(books, grid, edge_coordinates, edge_states, P; cost_basis_rule = true,
        market_maker = nothing, seed = 0, step = 1, trace = nothing) -> NamedTuple

Execute the orders of one step at the standing share price `P` (legacy clearing).

### Arguments
- `books`: cash and shares of every trader. Changed by the trades.
- `grid`: intentions of all traders (Buy = 0, Hold = 1, Sell = 2). Not changed.
- `edge_coordinates`: seats of the technical traders along the edge.
- `edge_states`: intentions of the technical traders along the edge.
- `P`: the share price at which every order trades (USD/share).
- `cost_basis_rule = true`: if `true`, a trader sells only above its average cost.
- `market_maker = nothing`: the dealer, from `build_market_maker`. Changed by the trades.
- `seed = 0`, `step = 1`: keys of the ordering used when not every order can be filled.
- `trace = nothing`: an optional record of the desired, affordable, and filled orders.

### Returns
- A named tuple with the numbers of executed buys and sells, the buys and
  sells that the traders could not afford (`suppressed_*`), and the affordable
  orders that the dealer did not fill (`market_maker_rejected_*`).

### Method
Buys and sells that the traders can afford are matched against each other. The
dealer takes the rest up to its limits on shares and cash. A dealer without
limits fills every affordable order.
"""
function execute_orders!(books::MyAgentBooks, grid::Array{Int64,2},
    edge_coordinates::Vector{Tuple{Int64,Int64}}, edge_states::Vector{Int64}, P::Float64;
    cost_basis_rule::Bool = true, market_maker::Union{Nothing,MyMarketMaker} = nothing,
    seed::Int64 = 0, step::Int64 = 1, trace::Union{Nothing,MyOrderTrace} = nothing)

    # Clear the optional record of orders -
    nrows, ncols = size(grid);
    if !isnothing(trace)
        for buffer in (trace.desired, trace.eligible, trace.filled)
            if size(buffer) != size(grid)
                throw(DimensionMismatch("order trace and grid sizes differ"));
            end
            fill!(buffer, 0);
        end
    end

    # Collect the orders that the traders can afford: the interior traders row
    # by row, then the technical traders along the edge -
    buyers = NTuple{3,Int64}[];
    sellers = NTuple{3,Int64}[];
    supp_b = 0;
    supp_s = 0;
    linear = LinearIndices(grid);
    for r in 2:nrows-1
        for c in 2:ncols-1
            suppressed = _screen_order!(buyers, sellers, trace, books, linear, r, c, grid[r, c], P, cost_basis_rule);
            if suppressed == 1
                supp_b += 1;
            elseif suppressed == -1
                supp_s += 1;
            end
        end
    end
    for i in eachindex(edge_coordinates)
        r, c = edge_coordinates[i];
        suppressed = _screen_order!(buyers, sellers, trace, books, linear, r, c, edge_states[i], P, cost_basis_rule);
        if suppressed == 1
            supp_b += 1;
        elseif suppressed == -1
            supp_s += 1;
        end
    end

    # How many buys and sells are filled. Buys and sells match each other, and
    # the dealer takes the difference up to its limits -
    B = length(buyers);
    S = length(sellers);
    fill_b = B;
    fill_s = S;
    if !isnothing(market_maker) && market_maker.unlimited == false
        if B > S
            dealer_capacity = max(0, market_maker.inventory - market_maker.min_inventory);
            fill_b = S + min(B - S, dealer_capacity);
        elseif S > B
            inventory_capacity = max(0, market_maker.max_inventory - market_maker.inventory);
            available_cash = max(0.0, market_maker.cash + market_maker.credit_limit);
            cash_capacity = floor(Int64, available_cash / P + 1.0e-12);
            fill_s = B + min(S - B, inventory_capacity, cash_capacity);
        end
    end

    # When only some orders are filled, a keyed ordering decides which -
    rejected_b = B - fill_b;
    rejected_s = S - fill_s;
    if rejected_b > 0
        _rank_for_rationing!(buyers, seed, step, 1);
    end
    if rejected_s > 0
        _rank_for_rationing!(sellers, seed, step, -1);
    end

    # Settle the filled orders -
    for i in 1:fill_b
        r, c, id = buyers[i];
        _settle_agent_order!(books, r, c, 1, P);
        if !isnothing(trace)
            trace.filled[r, c] = 1;
        end
    end
    for i in 1:fill_s
        r, c, id = sellers[i];
        _settle_agent_order!(books, r, c, -1, P);
        if !isnothing(trace)
            trace.filled[r, c] = -1;
        end
    end

    # The dealer takes the other side of the unmatched orders -
    if !isnothing(market_maker)
        market_maker.cash += P * (fill_b - fill_s);
        market_maker.inventory += fill_s - fill_b;
        if market_maker.unlimited == false
            if !(market_maker.cash ≥ -1.0e-8 - market_maker.credit_limit)
                error("market-maker cash limit violated");
            end
            if !(market_maker.min_inventory ≤ market_maker.inventory ≤ market_maker.max_inventory)
                error("market-maker inventory limit violated");
            end
            if abs(market_maker.cash) < 1.0e-10
                market_maker.cash = 0.0;
            end
        end
    end

    return (executed_buys = fill_b, executed_sells = fill_s,
        suppressed_buys = supp_b, suppressed_sells = supp_s,
        market_maker_rejected_buys = rejected_b, market_maker_rejected_sells = rejected_s);
end

# ---------------------------------------------------------------------------
# Model A
# ---------------------------------------------------------------------------

"""
    simulate(model::MyModelASimulation, price_data::Vector{Float64};
        initial_grid::Union{Nothing, Array{Int64,2}} = nothing,
        snapshot_steps::Union{Nothing, Vector{Int64}} = nothing, verbose::Bool = true) -> MySimulationResult

Run Model A: the edge traders read the price series `price_data`, and the
interior traders follow their rules.

### Arguments
- `model`: the settings of the run.
- `price_data`: the price series (USD/share). The run has one step per price.
- `initial_grid = nothing`: the starting grid. Without it, every trader starts in Hold.
- `snapshot_steps = nothing`: the steps at which the grid is stored. Without
  it, eight steps spread evenly on a log scale.
- `verbose = true`: if `true`, show a progress bar.

### Returns
- The stored grids, the price series, the net order imbalance at each step, and
  the intention of the edge traders at each step.
"""
function simulate(model::MyModelASimulation, price_data::Vector{Float64};
    initial_grid::Union{Nothing, Array{Int64,2}} = nothing,
    snapshot_steps::Union{Nothing, Vector{Int64}} = nothing, verbose::Bool = true)::MySimulationResult

    # Initialize -
    nrows = model.number_of_rows;
    ncols = model.number_of_cols;
    edge_model = model.edge_agent_model;
    α = edge_model.α;
    k = edge_model.k;
    edge_coords = edge_model.coordinates;
    T = length(price_data);
    snaps = _snapshot_steps(snapshot_steps, T);

    # Moving average and moving deviation of the whole price series -
    μ = compute_ema(price_data; α = α);
    σv = compute_ema_volatility(price_data, μ; α = α);

    # The starting grid and the traders -
    grid = fill(1, nrows, ncols);
    if !isnothing(initial_grid)
        grid = copy(initial_grid);
    end
    world, agents, rule_major = _build_ca_components(model);

    # Outputs -
    frames = Dict{Int64, Array{Int64,2}}();
    edge_states = Vector{Int64}(undef, T);
    net_imbal = Vector{Float64}(undef, T);
    prog = nothing;
    if verbose == true
        prog = Progress(T; desc = "Model A: ");
    end

    # main loop: one step per price -
    for t in 1:T

        # The edge traders compare the price with the band -
        estate = compute_band_state(price_data[t], μ[t], σv[t], k);
        edge_states[t] = estate;
        _set_edge_states!(grid, edge_coords, estate);

        # Net order imbalance before the traders update -
        net_imbal[t] = compute_net_imbalance(grid, edge_coords);

        # The interior traders update their intentions -
        grid = _ca_step(grid, world, agents, rule_major);
        if t in snaps
            frames[t] = copy(grid);
        end
        if verbose == true
            next!(prog);
        end
    end

    return MySimulationResult(frames, price_data, net_imbal, edge_states);
end

# ---------------------------------------------------------------------------
# Observers
# ---------------------------------------------------------------------------
#
# The Model B simulator calls the functions below at fixed points of a run. A
# new observer type adds its own methods for the functions that it needs. The
# methods here are the defaults, which change nothing.

"""
    market_trace(observer::AbstractMarketObserver)

Return the `MyOrderTrace` in which the simulator records the orders of each
step, or `nothing` (the default) for no record.
"""
function market_trace(observer::AbstractMarketObserver)
    return nothing;
end

"""
    market_supports_interior_technical(observer::AbstractMarketObserver) -> Bool

Say whether the observer can run with technical traders inside the grid. The
default is `false`.
"""
function market_supports_interior_technical(observer::AbstractMarketObserver)
    return false;
end

"""
    market_initialize!(observer::AbstractMarketObserver, config, grid, books, edges, dealer)

Called once before the first step. The default does nothing.
"""
function market_initialize!(observer::AbstractMarketObserver, config, grid, books, edges, dealer)
    return nothing;
end

"""
    market_before_step!(observer::AbstractMarketObserver, t, grid, books, price, mu, sigma, dealer)

Called at the start of step `t`, before the orders. The default does nothing.
"""
function market_before_step!(observer::AbstractMarketObserver, t, grid, books, price, mu, sigma, dealer)
    return nothing;
end

"""
    market_execute!(observer::AbstractMarketObserver, books, grid, edges, states, price;
        market_maker, cost_basis_rule, seed, step, trace) -> NamedTuple

Execute the orders of one step under reserve clearing. An observer can replace
this function to decide which orders reach the dealer. The default sends every
order to the dealer.
"""
function market_execute!(observer::AbstractMarketObserver, books, grid, edges, states, price;
    market_maker, cost_basis_rule, seed, step, trace)
    return execute_reserve_orders!(books, grid, edges, states, price; market_maker = market_maker,
        cost_basis_rule = cost_basis_rule, seed = seed, step = step, trace = trace);
end

"""
    market_after_execution!(observer::AbstractMarketObserver, t, grid, books, price, counts, dealer)

Called in step `t` after the orders are settled and the new share price is
set. The default does nothing.
"""
function market_after_execution!(observer::AbstractMarketObserver, t, grid, books, price, counts, dealer)
    return nothing;
end

"""
    market_ca_step(observer::AbstractMarketObserver, t, grid, world, agents, major) -> Array{Int64,2}

Update the intentions of the traders at step `t`. The default updates every
interior trader with its rule.
"""
function market_ca_step(observer::AbstractMarketObserver, t, grid, world, agents, major)
    return _ca_step(grid, world, agents, major);
end

# ---------------------------------------------------------------------------
# Model B
# ---------------------------------------------------------------------------

"""
    simulate(config::MyModelBConfiguration; initial_grid = nothing, snapshot_steps = nothing,
        intervention = nothing, minority_population = :all_sites, rule_activation_step = nothing,
        boundary_mode = :endogenous, activation_action = :rule, fixed_band_step = nothing,
        observer = nothing, clearing = :legacy, reserve_executor = nothing,
        revision_probability = 1.0, interior_technical_fraction = 0.0, verbose = true)
        -> MyModelBSimulationResult

Run Model B: the orders of the traders set the share price, and the technical
traders read that price.

### One step
1. Each trader in Buy orders one share, and each trader in Sell offers one
   share. The technical traders along the edge order by their own intentions.
2. The orders that the traders can afford are executed, and the cash and
   shares of the traders and the dealer change.
3. The executed orders set the new share price.
4. The moving average and the moving deviation of the share price are updated
   with the new price.
5. Each technical trader compares the new price with its band and chooses Buy,
   Hold, or Sell.
6. Every interior trader updates its intention from its four neighbors.

All random draws come from `config.seed`, so the same settings give the same output.

### Arguments
- `config`: the settings of the run.
- `initial_grid = nothing`: the starting grid, required for `config.initial_condition == :custom`.
- `snapshot_steps = nothing`: the steps at which the grid is stored. Without
  it, eight steps spread evenly on a log scale. Steps `0` and `steps` are always stored.
- `intervention = nothing`: a function `intervention(t, books)` called at the
  start of each step, which may change the cash and shares of the traders.
- `minority_population = :all_sites`: where the second rule may be placed,
  `:all_sites` or `:interior`. See `_build_ca_components`.
- `rule_activation_step = nothing`: the step of the rule switch. The chosen
  traders use the first rule until this step and the second rule from this
  step on. `steps + 1` gives the control, in which no trader switches.
  `nothing` gives the chosen traders the second rule from the start.
- `boundary_mode = :endogenous`: `:endogenous` lets the technical traders
  follow the share price. `:hold` keeps them in Hold, with the same seats and
  the same random draws.
- `activation_action = :rule`: what happens at `rule_activation_step`. `:rule`
  switches the rule of the chosen traders. `:sell_pulse` puts the chosen
  traders in Sell once and leaves their rule unchanged.
- `fixed_band_step = nothing`: from this step on, the technical traders use
  the band width of the step before it.
- `observer = nothing`: an observer, called at fixed points of each step. See
  the `market_...` functions.
- `clearing = :legacy`: how orders are executed. `:legacy` trades every order
  at the standing share price, and the net order imbalance moves the price by
  the factor `exp(λ * φ)`. `:reserve` trades all orders of a step at one price
  against the dealer's reserves, and the price is the dealer's cash divided by
  its shares.
- `reserve_executor = nothing`: a function that replaces
  `execute_reserve_orders!`, for example to collect fees. Requires `:reserve`.
- `revision_probability = 1.0`: the probability that an interior trader takes
  its new intention at a step. Otherwise the trader keeps its intention.
- `interior_technical_fraction = 0.0`: the fraction of interior seats that hold
  a technical trader. These traders follow `boundary_mode` like the technical
  traders along the edge, and they are not counted in the Buy, Hold, and Sell
  fractions. `market_layout` returns their seats.
- `verbose = true`: if `true`, show a progress bar.

### Returns
- A `MyModelBSimulationResult` with the stored grids and the full history of the market.
"""
function simulate(config::MyModelBConfiguration;
    initial_grid::Union{Nothing, Array{Int64,2}} = nothing,
    snapshot_steps::Union{Nothing, Vector{Int64}} = nothing,
    intervention::Union{Nothing, Function} = nothing,
    minority_population::Symbol = :all_sites,
    rule_activation_step::Union{Nothing, Int64} = nothing,
    boundary_mode::Symbol = :endogenous,
    activation_action::Symbol = :rule,
    fixed_band_step::Union{Nothing, Int64} = nothing,
    observer::Union{Nothing,AbstractMarketObserver} = nothing,
    clearing::Symbol = :legacy,
    reserve_executor::Union{Nothing,Function} = nothing,
    revision_probability::Float64 = 1.0,
    interior_technical_fraction::Float64 = 0.0,
    verbose::Bool = true)::MyModelBSimulationResult

    # Check the arguments -
    if !(0.0 <= revision_probability <= 1.0)
        throw(ArgumentError("revision_probability must lie in [0, 1]"));
    end
    if !isnothing(observer)
        if revision_probability != 1.0
            throw(ArgumentError("observers do not support lazy revision or interior technical traders"));
        end
        if interior_technical_fraction != 0.0 && market_supports_interior_technical(observer) == false
            throw(ArgumentError("observers do not support lazy revision or interior technical traders"));
        end
    end
    if !(clearing in (:legacy, :reserve))
        throw(ArgumentError("unknown clearing mechanism"));
    end
    if clearing == :legacy && !isnothing(reserve_executor)
        throw(ArgumentError("a custom reserve executor requires reserve clearing"));
    end
    if !(boundary_mode in (:endogenous, :hold))
        throw(ArgumentError("boundary_mode must be :endogenous or :hold"));
    end
    if !(activation_action in (:rule, :sell_pulse))
        throw(ArgumentError("activation_action must be :rule or :sell_pulse"));
    end
    if activation_action == :sell_pulse && isnothing(rule_activation_step)
        throw(ArgumentError("sell_pulse requires rule_activation_step"));
    end
    if !isnothing(fixed_band_step) && !(1 <= fixed_band_step <= config.steps)
        throw(ArgumentError("fixed_band_step must lie in 1:steps"));
    end

    # Initialize -
    nrows = config.number_of_rows;
    ncols = config.number_of_cols;
    steps = config.steps;
    α = config.α;
    k = config.k;
    λ = config.λ;
    P0 = config.P0;

    # Set up the market. The order of the random draws is fixed -
    setup = _market_setup(config; initial_grid = initial_grid, minority_population = minority_population,
        interior_technical_fraction = interior_technical_fraction);
    edge_coordinates = setup.edge_coordinates;
    edge_k = setup.edge_k;
    grid = setup.grid;
    world = setup.world;
    agents = setup.agents;
    rule_major = setup.rule_major;
    interior_technical = setup.interior_technical;
    interior_technical_k = setup.interior_technical_k;

    # Technical traders inside the grid start in Hold -
    n_technical = length(interior_technical);
    technical_now = fill(1, n_technical);
    technical_cell = falses(nrows, ncols);
    for coordinate in interior_technical
        technical_cell[coordinate[1], coordinate[2]] = true;
    end

    # A rule switch at a later step: the chosen traders start on the first rule
    # and get the second rule back at the switch. The control uses the step
    # steps + 1, so its traders never switch. Everything else is identical.
    target_minor_indices = Int64[];
    target_minor_rules = MyTwoDimensionalTotalisticWolframRuleModel[];
    if !isnothing(rule_activation_step)
        if !(1 <= rule_activation_step <= steps + 1)
            throw(ArgumentError("rule_activation_step must lie in 1:(steps + 1)"));
        end
        if isnothing(agents)
            throw(ArgumentError("delayed rule activation requires minority_fraction > 0"));
        end
        for i in eachindex(agents)
            agent = agents[i];
            if agent.rule.index != config.rule_minor_index
                continue;
            end
            push!(target_minor_indices, i);
            push!(target_minor_rules, agent.rule);
            agent.rule = rule_major;
        end
        if isempty(target_minor_indices)
            throw(ArgumentError("minority_fraction selected zero delayed-activation sites"));
        end
    end

    # The cash and shares of the traders, and the dealer -
    books = build_agent_books(config);
    n_edge = length(edge_coordinates);
    N_traders = (nrows - 2) * (ncols - 2) + n_edge;
    if clearing == :reserve
        market_maker = build_reserve_dealer(config, Int64(N_traders));
    else
        market_maker = build_market_maker(config, Int64(N_traders));
    end
    order_trace = nothing;
    if !isnothing(observer)
        market_initialize!(observer, config, grid, books, edge_coordinates, market_maker);
        order_trace = market_trace(observer);
    end

    # Outputs -
    prices = Vector{Float64}(undef, steps + 1);
    log_returns = Vector{Float64}(undef, steps);
    net_imbalance = Vector{Float64}(undef, steps);
    buy_fraction = Vector{Float64}(undef, steps + 1);
    hold_fraction = Vector{Float64}(undef, steps + 1);
    sell_fraction = Vector{Float64}(undef, steps + 1);
    edge_buy_count = Vector{Int64}(undef, steps);
    edge_hold_count = Vector{Int64}(undef, steps);
    edge_sell_count = Vector{Int64}(undef, steps);
    ema_price = Vector{Float64}(undef, steps + 1);
    ema_volatility = Vector{Float64}(undef, steps + 1);
    band_lower = Vector{Float64}(undef, steps + 1);
    band_upper = Vector{Float64}(undef, steps + 1);
    executed_buys = Vector{Int64}(undef, steps);
    executed_sells = Vector{Int64}(undef, steps);
    suppressed_buys = Vector{Int64}(undef, steps);
    suppressed_sells = Vector{Int64}(undef, steps);
    market_maker_rejected_buys = Vector{Int64}(undef, steps);
    market_maker_rejected_sells = Vector{Int64}(undef, steps);
    total_cash = Vector{Float64}(undef, steps + 1);
    total_shares = Vector{Int64}(undef, steps + 1);
    market_maker_cash = Vector{Float64}(undef, steps + 1);
    market_maker_inventory = Vector{Int64}(undef, steps + 1);

    # The market at the start of the run -
    prices[1] = P0;
    ema_price[1] = P0;
    ema_volatility[1] = 0.0;
    band_lower[1] = P0;
    band_upper[1] = P0;
    buy_fraction[1], hold_fraction[1], sell_fraction[1] = _market_fractions(grid, technical_cell, n_technical);
    total_cash[1], total_shares[1] = compute_book_totals(books, edge_coordinates);
    market_maker_cash[1] = market_maker.cash;
    market_maker_inventory[1] = market_maker.inventory;

    # The technical traders along the edge start in Hold -
    edge_now = fill(1, n_edge);
    edge_switches = 0;

    # Stored grids: the start, the last step, and the requested steps -
    snaps = _snapshot_steps(snapshot_steps, steps);
    push!(snaps, steps);
    frames = Dict{Int64, Array{Int64,2}}();
    frames[0] = copy(grid);

    μ = P0;
    σ = 0.0;
    frozen_deviation = 0.0;
    prog = nothing;
    if verbose == true
        prog = Progress(steps; desc = "Model B: ");
    end

    # main loop: one pass per time step -
    for t in 1:steps

        # Optional: freeze the band width at its value before this step -
        if !isnothing(fixed_band_step) && t == fixed_band_step
            frozen_deviation = σ;
        end

        # Optional rule switch: the chosen traders get the second rule, or are put in Sell once -
        if !isnothing(rule_activation_step) && t == rule_activation_step
            for j in eachindex(target_minor_indices)
                i = target_minor_indices[j];
                if activation_action == :rule
                    agents[i].rule = target_minor_rules[j];
                else
                    r, c = world.states[i];
                    grid[r, c] = 2;
                end
            end
        end

        # Optional changes before the orders of this step -
        if !isnothing(intervention)
            intervention(t, books);
        end
        if !isnothing(observer)
            market_before_step!(observer, t, grid, books, prices[t], μ, σ, market_maker);
        end

        # Execute the orders that the traders can afford -
        if clearing == :reserve && !isnothing(reserve_executor)
            counts = reserve_executor(books, grid, edge_coordinates, edge_now, prices[t];
                cost_basis_rule = config.cost_basis_rule, market_maker = market_maker,
                seed = config.seed, step = Int64(t), trace = order_trace);
        elseif clearing == :reserve && !isnothing(observer)
            # The observer decides which orders reach the dealer.
            counts = market_execute!(observer, books, grid, edge_coordinates, edge_now, prices[t];
                cost_basis_rule = config.cost_basis_rule, market_maker = market_maker,
                seed = config.seed, step = Int64(t), trace = order_trace);
        elseif clearing == :reserve
            counts = execute_reserve_orders!(books, grid, edge_coordinates, edge_now, prices[t];
                cost_basis_rule = config.cost_basis_rule, market_maker = market_maker,
                seed = config.seed, step = Int64(t), trace = order_trace);
        else
            counts = execute_orders!(books, grid, edge_coordinates, edge_now, prices[t];
                cost_basis_rule = config.cost_basis_rule, market_maker = market_maker,
                seed = config.seed, step = Int64(t), trace = order_trace);
        end
        executed_buys[t] = counts.executed_buys;
        executed_sells[t] = counts.executed_sells;
        suppressed_buys[t] = counts.suppressed_buys;
        suppressed_sells[t] = counts.suppressed_sells;
        market_maker_rejected_buys[t] = counts.market_maker_rejected_buys;
        market_maker_rejected_sells[t] = counts.market_maker_rejected_sells;
        total_cash[t + 1], total_shares[t + 1] = compute_book_totals(books, edge_coordinates);
        market_maker_cash[t + 1] = market_maker.cash;
        market_maker_inventory[t + 1] = market_maker.inventory;

        # The executed orders set the new share price -
        φ = (counts.executed_buys - counts.executed_sells) / N_traders;
        net_imbalance[t] = φ;
        if clearing == :reserve
            P = counts.next_price;
            log_returns[t] = log(P / prices[t]);
        else
            P = prices[t] * exp(λ * φ);
            log_returns[t] = λ * φ;
        end
        prices[t + 1] = P;
        if !isnothing(observer)
            market_after_execution!(observer, t, grid, books, P, counts, market_maker);
        end

        # The moving average and the moving deviation see the new price -
        μ = μ + α * (P - μ);
        σ = σ + α * (abs(P - μ) - σ);
        ema_price[t + 1] = μ;
        ema_volatility[t + 1] = σ;
        decision_deviation = σ;
        if !isnothing(fixed_band_step) && t >= fixed_band_step
            decision_deviation = frozen_deviation;
        end
        band_lower[t + 1] = μ - k * decision_deviation;
        band_upper[t + 1] = μ + k * decision_deviation;

        # The technical traders compare the new price with their bands, or stay in Hold -
        if boundary_mode == :endogenous
            for i in 1:n_edge
                e = compute_band_state(P, μ, decision_deviation, edge_k[i]);
                if e != edge_now[i]
                    edge_switches += 1;
                end
                edge_now[i] = e;
            end
            for j in 1:n_technical
                technical_now[j] = compute_band_state(P, μ, decision_deviation, interior_technical_k[j]);
            end
        else
            fill!(edge_now, 1);
        end

        # Count the intentions of the technical traders along the edge -
        number_in_buy = 0;
        number_in_hold = 0;
        number_in_sell = 0;
        for e in edge_now
            if e == 0
                number_in_buy += 1;
            elseif e == 1
                number_in_hold += 1;
            elseif e == 2
                number_in_sell += 1;
            end
        end
        edge_buy_count[t] = number_in_buy;
        edge_hold_count[t] = number_in_hold;
        edge_sell_count[t] = number_in_sell;
        _set_edge_states!(grid, edge_coordinates, edge_now);
        _set_edge_states!(grid, interior_technical, technical_now);

        # The interior traders update their intentions. With a revision
        # probability below one, some traders keep their intention. Technical
        # traders inside the grid keep the intention from their band.
        previous = grid;
        if isnothing(observer)
            grid = _ca_step(grid, world, agents, rule_major);
        else
            grid = market_ca_step(observer, t, grid, world, agents, rule_major);
        end
        if revision_probability < 1.0
            _keep_unrevised!(grid, previous, config.seed, Int64(t), revision_probability);
        end
        _set_edge_states!(grid, interior_technical, technical_now);
        buy_fraction[t + 1], hold_fraction[t + 1], sell_fraction[t + 1] = _market_fractions(grid, technical_cell, n_technical);

        if t in snaps
            frames[t] = copy(grid);
        end
        if verbose == true
            next!(prog);
        end
    end

    return MyModelBSimulationResult(
        frames, prices, log_returns, net_imbalance,
        buy_fraction, hold_fraction, sell_fraction,
        edge_buy_count, edge_hold_count, edge_sell_count, edge_switches,
        ema_price, ema_volatility, band_lower, band_upper,
        executed_buys, executed_sells, suppressed_buys, suppressed_sells,
        market_maker_rejected_buys, market_maker_rejected_sells,
        total_cash, total_shares, market_maker_cash, market_maker_inventory,
        books, market_maker,
        edge_coordinates, edge_k, config);
end
