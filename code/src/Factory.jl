# Factory.jl — functions that build the types of the market model.
#
# Most types are built with build(modeltype, data), where data is a named
# tuple of settings.

# ---------------------------------------------------------------------------
# Rules, the grid, and traders
# ---------------------------------------------------------------------------

"""
    build(modeltype::Type{MyTwoDimensionalTotalisticWolframRuleModel}, data::NamedTuple)
        -> MyTwoDimensionalTotalisticWolframRuleModel

Build a totalistic rule from its rule number.

### Arguments
- `modeltype`: the type to build.
- `data`: a named tuple with the fields
    - `index`: the rule number.
    - `colors`: the number of intentions, `3`.
    - `radius`: the number of neighbors, `4`.

### Returns
- The rule. The digits of the rule number in base `colors` are the responses
  of the rule: digit `c` (counted from zero) is the next intention of a trader
  whose neighbors' intentions sum to `c`.
"""
function build(modeltype::Type{MyTwoDimensionalTotalisticWolframRuleModel},
    data::NamedTuple)::MyTwoDimensionalTotalisticWolframRuleModel

    # Initialize -
    index = data.index;
    levels = data.colors;
    radius = data.radius;
    model = modeltype();

    # The digits of the rule number give the next intention for each neighbor sum -
    n_configs = length(range(0, stop = (levels - 1), step = (1 / radius)));
    rule_digits = digits(index, base = levels, pad = n_configs);
    rule = Dict{Int64,Int64}();
    for i in 0:n_configs-1
        rule[i] = rule_digits[i + 1];
    end

    # From the mean intention of the neighbors, rounded to two digits, to their sum -
    Q = Dict{Float64,Int64}();
    values = range(0.0, stop = (levels - 1), step = (1 / radius));
    for i in eachindex(values)
        Q[round(values[i], digits = 2)] = i - 1;
    end

    # Populate the model -
    model.index = index;
    model.radius = radius;
    model.number_of_colors = levels;
    model.rule = rule;
    model.neighborhoodstatesmap = Q;
    model.weights = fill(1.0 / radius, radius);
    return model;
end

"""
    build(modeltype::Type{MyTwoDimensionalFixedBoundaryGridWorld}, data::NamedTuple)
        -> MyTwoDimensionalFixedBoundaryGridWorld

Build the grid world.

### Arguments
- `modeltype`: the type to build.
- `data`: a named tuple with the fields `width` (number of columns) and `height` (number of rows).

### Returns
- The grid world. Seats are numbered row by row, starting at `1`.
"""
function build(modeltype::Type{MyTwoDimensionalFixedBoundaryGridWorld},
    data::NamedTuple)::MyTwoDimensionalFixedBoundaryGridWorld

    # Initialize -
    model = modeltype();
    width = data.width;
    height = data.height;

    # Number the seats row by row -
    states = Dict{Int64, Tuple{Int64,Int64}}();
    coordinates = Dict{Tuple{Int64,Int64}, Int64}();
    idx = 1;
    for r in 1:height
        for c in 1:width
            states[idx] = (r, c);
            coordinates[(r, c)] = idx;
            idx += 1;
        end
    end

    # Populate the model -
    model.width = width;
    model.height = height;
    model.states = states;
    model.coordinates = coordinates;
    return model;
end

"""
    build(modeltype::Type{MySimpleTwoDimensionalAgentModel}, world::MyTwoDimensionalFixedBoundaryGridWorld,
        data::NamedTuple) -> MySimpleTwoDimensionalAgentModel

Build one trader and find its neighbors.

### Arguments
- `modeltype`: the type to build.
- `world`: the grid world.
- `data`: a named tuple with the fields `index` (the number of the trader's seat) and `rule` (the trader's rule).

### Returns
- The trader. Its neighbors are listed in the order left, right, up, down, and
  a neighbor outside the grid is `-1`.
"""
function build(modeltype::Type{MySimpleTwoDimensionalAgentModel}, world::MyTwoDimensionalFixedBoundaryGridWorld,
    data::NamedTuple)::MySimpleTwoDimensionalAgentModel

    # Initialize -
    model = modeltype();
    index = data.index;
    rule = data.rule;
    radius = rule.radius;
    pos = world.states[index];
    moves = [(0, -1), (0, 1), (-1, 0), (1, 0)]; # left, right, up, down

    # Find the seat number of each neighbor -
    connections = Vector{Int64}(undef, radius);
    for i in 1:radius
        move = moves[i];
        newpos = (pos[1] + move[1], pos[2] + move[2]);
        connections[i] = get(world.coordinates, newpos, -1);
    end

    # Populate the model -
    model.index = index;
    model.rule = rule;
    model.connections = connections;
    return model;
end

# ---------------------------------------------------------------------------
# Edge traders and the first two simulators
# ---------------------------------------------------------------------------

"""
    build(modeltype::Type{MyBandEdgeAgentModel}, data::NamedTuple) -> MyBandEdgeAgentModel

Build the edge traders of Model A.

### Arguments
- `modeltype`: the type to build.
- `data`: a named tuple with the fields
    - `α`: the learning rate of the moving average.
    - `k`: the half-width of the band.
    - `coordinates` (optional): the seats of the edge traders. Without it, give
      `number_of_rows` and `number_of_cols`, and the edge traders sit at the
      middle of the top, bottom, and left edges.

### Returns
- The edge traders.
"""
function build(modeltype::Type{MyBandEdgeAgentModel}, data::NamedTuple)::MyBandEdgeAgentModel

    model = modeltype();
    model.α = data.α;
    model.k = data.k;

    if haskey(data, :coordinates)
        model.coordinates = data.coordinates;
    else
        nrows = data.number_of_rows;
        ncols = data.number_of_cols;
        mid_row = div(nrows, 2);
        mid_col = div(ncols, 2);
        model.coordinates = Set{Tuple{Int64,Int64}}([
            (1, mid_col),     # top middle
            (nrows, mid_col), # bottom middle
            (mid_row, 1),     # left middle
        ]);
    end
    return model;
end

"""
    build(modeltype::Type{MyEndogenousPriceModel}, data::NamedTuple) -> MyEndogenousPriceModel

Build the price model.

### Arguments
- `modeltype`: the type to build.
- `data`: a named tuple with the fields `λ` (price impact) and `P0` (starting share price, USD/share).
"""
function build(modeltype::Type{MyEndogenousPriceModel}, data::NamedTuple)::MyEndogenousPriceModel

    model = modeltype();
    model.λ = data.λ;
    model.P0 = data.P0;
    return model;
end

"""
    build(modeltype::Type{MyModelASimulation}, data::NamedTuple) -> MyModelASimulation

Build the settings of a Model A run.

### Arguments
- `modeltype`: the type to build.
- `data`: a named tuple with the required fields `number_of_rows`,
  `number_of_cols`, `rule_major_index`, and `edge_agent_model`, and the
  optional fields `number_of_colors` (`3`), `radius` (`4`),
  `rule_minor_index` (`19286`), and `minority_fraction` (`0.0`).
"""
function build(modeltype::Type{MyModelASimulation}, data::NamedTuple)::MyModelASimulation

    model = modeltype();
    model.number_of_rows = data.number_of_rows;
    model.number_of_cols = data.number_of_cols;
    model.number_of_colors = get(data, :number_of_colors, 3);
    model.radius = get(data, :radius, 4);
    model.rule_major_index = data.rule_major_index;
    model.rule_minor_index = get(data, :rule_minor_index, 19286);
    model.minority_fraction = get(data, :minority_fraction, 0.0);
    model.edge_agent_model = data.edge_agent_model;
    return model;
end

"""
    build(modeltype::Type{MyModelBSimulation}, data::NamedTuple) -> MyModelBSimulation

Build the settings of an early Model B run.

### Arguments
- `modeltype`: the type to build.
- `data`: the fields of `MyModelASimulation`, and the required field `price_model`.
"""
function build(modeltype::Type{MyModelBSimulation}, data::NamedTuple)::MyModelBSimulation

    model = modeltype();
    model.number_of_rows = data.number_of_rows;
    model.number_of_cols = data.number_of_cols;
    model.number_of_colors = get(data, :number_of_colors, 3);
    model.radius = get(data, :radius, 4);
    model.rule_major_index = data.rule_major_index;
    model.rule_minor_index = get(data, :rule_minor_index, 19286);
    model.minority_fraction = get(data, :minority_fraction, 0.0);
    model.edge_agent_model = data.edge_agent_model;
    model.price_model = data.price_model;
    return model;
end

# ---------------------------------------------------------------------------
# Model B: the orders of the traders set the share price
# ---------------------------------------------------------------------------

"""
    build(modeltype::Type{MyModelBConfiguration}, data::NamedTuple) -> MyModelBConfiguration

Build the settings of a Model B run, fill in the defaults, and check the values.

### Arguments
- `modeltype`: the type to build.
- `data`: a named tuple with the required fields `number_of_rows` and
  `number_of_cols`, and the optional fields (default in parentheses)
  `number_of_colors` (`3`), `radius` (`4`), `steps` (`200`), `seed` (`42`),
  `initial_condition` (`:balanced_perturbation`), `initial_buy_fraction`
  (`0.05`), `initial_sell_fraction` (`0.05`), `edge_fraction` (`0.25`), `α`
  (`1/60`), `k` (`1.0`), `λ` (`0.01`), `P0` (`100.0`), `minority_fraction`
  (`0.20`), `rule_major_index` (`19280`), `rule_minor_index` (`19286`),
  `initial_cash` (`1000.0`), `initial_shares` (`10`), `cost_basis_rule`
  (`true`), `edge_band_spread` (`0.5`), and `market_maker_capacity` (`Inf`).

### Returns
- The settings. The function throws an `ArgumentError` when a value is out of range.
"""
function build(modeltype::Type{MyModelBConfiguration}, data::NamedTuple)::MyModelBConfiguration

    # Populate the model -
    model = modeltype();
    model.number_of_rows = data.number_of_rows;
    model.number_of_cols = data.number_of_cols;
    model.number_of_colors = get(data, :number_of_colors, 3);
    model.radius = get(data, :radius, 4);
    model.steps = get(data, :steps, 200);
    model.seed = get(data, :seed, 42);
    model.initial_condition = get(data, :initial_condition, :balanced_perturbation);
    model.initial_buy_fraction = get(data, :initial_buy_fraction, 0.05);
    model.initial_sell_fraction = get(data, :initial_sell_fraction, 0.05);
    model.edge_fraction = get(data, :edge_fraction, 0.25);
    model.α = get(data, :α, 1 / 60);
    model.k = get(data, :k, 1.0);
    model.λ = get(data, :λ, 0.01);
    model.P0 = get(data, :P0, 100.0);
    model.minority_fraction = get(data, :minority_fraction, 0.20);
    model.rule_major_index = get(data, :rule_major_index, 19280);
    model.rule_minor_index = get(data, :rule_minor_index, 19286);
    model.initial_cash = get(data, :initial_cash, 1000.0);
    model.initial_shares = get(data, :initial_shares, 10);
    model.cost_basis_rule = get(data, :cost_basis_rule, true);
    model.edge_band_spread = get(data, :edge_band_spread, 0.5);
    model.market_maker_capacity = get(data, :market_maker_capacity, Inf);

    # Check the values -
    if !(model.steps > 0)
        throw(ArgumentError("steps must be positive (got $(model.steps))"));
    end
    if !(model.number_of_rows ≥ 3 && model.number_of_cols ≥ 3)
        throw(ArgumentError("grid must be at least 3×3 to have interior cells"));
    end
    if !(0.0 ≤ model.initial_buy_fraction ≤ 1.0)
        throw(ArgumentError("initial_buy_fraction must be in [0, 1] (got $(model.initial_buy_fraction))"));
    end
    if !(0.0 ≤ model.initial_sell_fraction ≤ 1.0)
        throw(ArgumentError("initial_sell_fraction must be in [0, 1] (got $(model.initial_sell_fraction))"));
    end
    if !(0.0 ≤ model.edge_fraction ≤ 1.0)
        throw(ArgumentError("edge_fraction must be in [0, 1] (got $(model.edge_fraction))"));
    end
    if !(0.0 ≤ model.minority_fraction ≤ 1.0)
        throw(ArgumentError("minority_fraction must be in [0, 1] (got $(model.minority_fraction))"));
    end
    if !(model.initial_buy_fraction + model.initial_sell_fraction ≤ 1.0)
        throw(ArgumentError("initial_buy_fraction + initial_sell_fraction must be ≤ 1"));
    end
    if !(model.initial_condition in (:all_hold, :balanced_perturbation, :custom))
        throw(ArgumentError("unknown initial_condition $(model.initial_condition); " *
            "use :all_hold, :balanced_perturbation, or :custom"));
    end
    if !(model.P0 > 0.0)
        throw(ArgumentError("P0 must be positive (got $(model.P0))"));
    end
    if !(model.initial_cash ≥ 0.0)
        throw(ArgumentError("initial_cash must be ≥ 0 (got $(model.initial_cash))"));
    end
    if !(model.initial_shares ≥ 0)
        throw(ArgumentError("initial_shares must be ≥ 0 (got $(model.initial_shares))"));
    end
    if !(0.0 ≤ model.edge_band_spread < 1.0)
        throw(ArgumentError("edge_band_spread must be in [0, 1) (got $(model.edge_band_spread))"));
    end
    if !(!isnan(model.market_maker_capacity) && model.market_maker_capacity ≥ 0.0)
        throw(ArgumentError("market_maker_capacity must be nonnegative or Inf " *
            "(got $(model.market_maker_capacity))"));
    end
    return model;
end

"""
    build_edge_coordinates(nrows::Int64, ncols::Int64, edge_fraction::Float64, rng::AbstractRNG)
        -> Vector{Tuple{Int64,Int64}}

Choose the edge seats that hold a technical trader.

### Arguments
- `nrows`, `ncols`: the size of the grid.
- `edge_fraction`: the fraction of edge seats that hold a technical trader.
- `rng`: the random number generator.

### Returns
- The seats of the technical traders along the edge, sorted. The other edge
  seats hold no trader and stay in Hold.
"""
function build_edge_coordinates(nrows::Int64, ncols::Int64, edge_fraction::Float64,
    rng::AbstractRNG)::Vector{Tuple{Int64,Int64}}

    # List the edge seats: the top and bottom rows, then the left and right columns -
    boundary = Tuple{Int64,Int64}[];
    for c in 1:ncols
        push!(boundary, (1, c));
        push!(boundary, (nrows, c));
    end
    for r in 2:nrows-1
        push!(boundary, (r, 1));
        push!(boundary, (r, ncols));
    end

    # Draw the seats without replacement -
    n_edge = round(Int, edge_fraction * length(boundary));
    permutation = randperm(rng, length(boundary));
    selected = boundary[permutation[1:n_edge]];
    return sort(selected);
end

"""
    build_initial_grid(config::MyModelBConfiguration, rng::AbstractRNG;
        custom_grid::Union{Nothing, Array{Int64,2}} = nothing) -> Array{Int64,2}

Build the starting grid of intentions.

### Arguments
- `config`: the settings of the run. `config.initial_condition` selects the starting grid.
    - `:all_hold`: every trader starts in Hold.
    - `:balanced_perturbation`: every trader starts in Hold, and then the
      fractions `initial_buy_fraction` and `initial_sell_fraction` of the
      interior traders, drawn without replacement, start in Buy and in Sell.
    - `:custom`: a copy of `custom_grid`.
- `rng`: the random number generator.
- `custom_grid`: the starting grid for `:custom`.

### Returns
- The starting grid (Buy = 0, Hold = 1, Sell = 2).
"""
function build_initial_grid(config::MyModelBConfiguration, rng::AbstractRNG;
    custom_grid::Union{Nothing, Array{Int64,2}} = nothing)::Array{Int64,2}

    nrows = config.number_of_rows;
    ncols = config.number_of_cols;

    # A custom grid is checked and copied -
    if config.initial_condition == :custom
        if isnothing(custom_grid)
            throw(ArgumentError(":custom initial_condition requires an initial_grid"));
        end
        if size(custom_grid) != (nrows, ncols)
            throw(ArgumentError("initial_grid size $(size(custom_grid)) ≠ ($(nrows), $(ncols))"));
        end
        for s in custom_grid
            if !(s in (0, 1, 2))
                throw(ArgumentError("initial_grid entries must be 0 (Buy), 1 (Hold), or 2 (Sell)"));
            end
        end
        return copy(custom_grid);
    end

    # Every trader starts in Hold -
    grid = fill(1, nrows, ncols);
    if config.initial_condition == :all_hold
        return grid;
    end

    # List the interior seats, column by column -
    interior = Tuple{Int64,Int64}[];
    for c in 2:ncols-1
        for r in 2:nrows-1
            push!(interior, (r, c));
        end
    end
    N_int = length(interior);
    n_buy = round(Int, config.initial_buy_fraction * N_int);
    n_sell = round(Int, config.initial_sell_fraction * N_int);
    if !(n_buy + n_sell ≤ N_int)
        throw(ArgumentError("initial Buy+Sell cells ($(n_buy)+$(n_sell)) exceed the " *
            "$(N_int) interior cells; reduce the initial fractions"));
    end

    # The first seats of a random order start in Buy, the next seats in Sell -
    perm = randperm(rng, N_int);
    for i in 1:n_buy
        r, c = interior[perm[i]];
        grid[r, c] = 0;
    end
    for i in (n_buy + 1):(n_buy + n_sell)
        r, c = interior[perm[i]];
        grid[r, c] = 2;
    end
    return grid;
end

"""
    build_agent_books(config::MyModelBConfiguration) -> MyAgentBooks

Build the cash and shares of every trader. Each trader starts with
`config.initial_cash` and `config.initial_shares`, and its average cost starts
at the starting share price `config.P0`.
"""
function build_agent_books(config::MyModelBConfiguration)::MyAgentBooks

    nrows = config.number_of_rows;
    ncols = config.number_of_cols;
    cash = fill(config.initial_cash, nrows, ncols);
    shares = fill(config.initial_shares, nrows, ncols);
    avg_cost = fill(config.P0, nrows, ncols);
    return MyAgentBooks(cash, shares, avg_cost);
end

"""
    build_market_maker(config::MyModelBConfiguration, n_traders::Int64) -> MyMarketMaker

Build the dealer for legacy clearing, in which every order trades at the
standing share price.

### Arguments
- `config`: the settings of the run. `config.market_maker_capacity` is the dealer depth `h`.
- `n_traders`: the number of traders.

### Returns
- For a finite `h`, a dealer with `H = round(h * n_traders)` shares and
  `P0 * H` cash, which may hold between `0` and `2H` shares and cannot borrow.
  For `h = Inf`, a dealer without limits that starts with no cash and no shares.
"""
function build_market_maker(config::MyModelBConfiguration, n_traders::Int64)::MyMarketMaker

    if !(n_traders > 0)
        throw(ArgumentError("n_traders must be positive"));
    end

    # A dealer without limits -
    if isinf(config.market_maker_capacity)
        return MyMarketMaker(0.0, 0, 0.0, 0, typemin(Int64), typemax(Int64), Inf, true);
    end

    # A dealer with H shares and the cash to buy H more at the starting price -
    H = round(Int64, config.market_maker_capacity * n_traders);
    return MyMarketMaker(config.P0 * H, H, config.P0 * H, H, 0, 2H, 0.0, false);
end

"""
    build_edge_bands(k::Float64, spread::Float64, n_edge::Int64, rng::AbstractRNG) -> Vector{Float64}

Draw the band half-width of each technical trader.

### Arguments
- `k`: the middle half-width.
- `spread`: the spread of the half-widths. Each half-width is drawn uniformly
  between `k * (1 - spread)` and `k * (1 + spread)`.
- `n_edge`: the number of technical traders.
- `rng`: the random number generator.

### Returns
- The half-widths. A zero `spread` returns `k` for every trader and still uses
  `n_edge` random draws, so that later draws do not depend on `spread`.
"""
function build_edge_bands(k::Float64, spread::Float64, n_edge::Int64, rng::AbstractRNG)::Vector{Float64}
    u = rand(rng, n_edge);
    return k .* (1.0 .- spread .+ 2.0 .* spread .* u);
end

"""
    MyOrderTrace(nrows::Integer, ncols::Integer) -> MyOrderTrace

Build an empty record of orders for a grid with `nrows` rows and `ncols` columns.
"""
function MyOrderTrace(nrows::Integer, ncols::Integer)
    desired = zeros(Int8, nrows, ncols);
    eligible = zeros(Int8, nrows, ncols);
    filled = zeros(Int8, nrows, ncols);
    return MyOrderTrace(desired, eligible, filled);
end

# ---------------------------------------------------------------------------
# Setup of a run: who holds which rule, and where the technical traders sit
# ---------------------------------------------------------------------------

"""
    _build_ca_components(sim_model::AbstractSimulationModel; rng::AbstractRNG = Random.default_rng(),
        minority_population::Symbol = :all_sites,
        excluded::Vector{Tuple{Int64,Int64}} = Tuple{Int64,Int64}[]) -> Tuple

Build the rules and the traders of a run.

### Arguments
- `sim_model`: the settings of the run.
- `rng`: the random number generator that places the second rule.
- `minority_population`: where the second rule may be placed. `:all_sites`
  draws from every seat of the grid. `:interior` draws from the interior seats,
  so that exactly the fraction `minority_fraction` of the interior traders gets
  the second rule.
- `excluded`: interior seats that never get the second rule. Requires `:interior`.

### Returns
- The tuple `(world, agents, rule_major)`. When `minority_fraction` is zero,
  every trader uses `rule_major`, and `world` and `agents` are `nothing`.
"""
function _build_ca_components(sim_model::AbstractSimulationModel; rng::AbstractRNG = Random.default_rng(),
    minority_population::Symbol = :all_sites,
    excluded::Vector{Tuple{Int64,Int64}} = Tuple{Int64,Int64}[])

    # Initialize -
    nrows = sim_model.number_of_rows;
    ncols = sim_model.number_of_cols;
    ncolors = sim_model.number_of_colors;
    radius = sim_model.radius;
    f = sim_model.minority_fraction;
    rule_major = build(MyTwoDimensionalTotalisticWolframRuleModel, (
        index = sim_model.rule_major_index, colors = ncolors, radius = radius));

    # Check the arguments -
    if !(minority_population in (:all_sites, :interior))
        throw(ArgumentError("minority_population must be :all_sites or :interior"));
    end
    if !isempty(excluded) && minority_population != :interior
        throw(ArgumentError("excluded cells require minority_population = :interior"));
    end

    # One rule for every trader -
    if f ≈ 0.0
        return (nothing, nothing, rule_major);
    end

    # Every trader starts on the first rule -
    rule_minor = build(MyTwoDimensionalTotalisticWolframRuleModel, (
        index = sim_model.rule_minor_index, colors = ncolors, radius = radius));
    world = build(MyTwoDimensionalFixedBoundaryGridWorld, (width = ncols, height = nrows));
    N = nrows * ncols;
    agents = Array{MySimpleTwoDimensionalAgentModel,1}(undef, N);
    for i in 1:N
        agents[i] = build(MySimpleTwoDimensionalAgentModel, world, (rule = rule_major, index = i));
    end

    if minority_population == :all_sites

        # Draw seats one at a time until enough distinct seats hold the second
        # rule. Earlier results depend on this order of draws, so it must not change.
        n_minor = round(Int, f * N);
        visited = Set{Int64}();
        while length(visited) < n_minor
            j = rand(rng, 1:N);
            if j ∉ visited
                agents[j].rule = rule_minor;
                push!(visited, j);
            end
        end
    else

        # List the interior seats row by row, and put them in a random order -
        candidates = Int64[];
        for r in 2:nrows-1
            for c in 2:ncols-1
                push!(candidates, world.coordinates[(r, c)]);
            end
        end
        n_minor = round(Int, f * length(candidates));
        order = candidates[randperm(rng, length(candidates))];

        # Drop the excluded seats. The next seat of the same random order takes
        # the place of an excluded seat.
        if !isempty(excluded)
            skip = Set{Int64}();
            for coordinate in excluded
                push!(skip, world.coordinates[coordinate]);
            end
            kept = Int64[];
            for j in order
                if j ∉ skip
                    push!(kept, j);
                end
            end
            order = kept;
            if length(order) < n_minor
                throw(ArgumentError("too few interior cells outside the excluded set"));
            end
        end

        # The first seats of the random order get the second rule -
        for i in 1:n_minor
            j = order[i];
            agents[j].rule = rule_minor;
        end
    end

    return (world, agents, rule_major);
end

"""
    _interior_technical_cells(config::MyModelBConfiguration, fraction::Float64) -> Vector{Tuple{Int64,Int64}}

Choose the interior seats that hold a technical trader.

### Arguments
- `config`: the settings of the run.
- `fraction`: the fraction of interior seats that hold a technical trader.

### Returns
- The chosen seats, sorted. Each interior seat gets a score computed from the
  seed and the seat, and the seats with the lowest scores are chosen. The
  choice uses no random draws and does not depend on the fraction of traders
  that switch rules, so a run and its control place these traders identically.
"""
function _interior_technical_cells(config::MyModelBConfiguration, fraction::Float64)

    if !(0.0 <= fraction < 1.0)
        throw(ArgumentError("interior_technical_fraction must lie in [0, 1)"));
    end
    nrows = config.number_of_rows;
    ncols = config.number_of_cols;
    n = round(Int, fraction * (nrows - 2) * (ncols - 2));
    if n == 0
        return Tuple{Int64,Int64}[];
    end

    # Score every interior seat. The seat number breaks ties -
    linear = LinearIndices((nrows, ncols));
    cells = Tuple{Int64,Int64}[];
    scores = Tuple{UInt64,Int64}[];
    for c in 2:ncols-1
        for r in 2:nrows-1
            id = Int64(linear[r, c]);
            push!(cells, (r, c));
            push!(scores, (_placement_score(config.seed, id), id));
        end
    end

    # Keep the n seats with the lowest scores -
    order = sortperm(scores);
    chosen = cells[order[1:n]];
    return sort(chosen);
end

"""
    _market_setup(config::MyModelBConfiguration; initial_grid::Union{Nothing, Array{Int64,2}} = nothing,
        minority_population::Symbol = :all_sites, interior_technical_fraction::Float64 = 0.0) -> NamedTuple

Make the random draws that set up a run, in a fixed order: (1) the seats of the
technical traders along the edge, (2) their band half-widths, (3) the starting
grid, (4) the traders that get the second rule, and, only for a positive
`interior_technical_fraction`, (5) the band half-widths of the technical
traders inside the grid.

### Returns
- A named tuple with `edge_coordinates`, `edge_k`, `grid`, `world`, `agents`,
  `rule_major`, `interior_technical`, and `interior_technical_k`. Technical
  traders inside the grid start in Hold and never get the second rule.
"""
function _market_setup(config::MyModelBConfiguration; initial_grid::Union{Nothing, Array{Int64,2}} = nothing,
    minority_population::Symbol = :all_sites, interior_technical_fraction::Float64 = 0.0)

    rng = Xoshiro(config.seed);

    # (1) and (2): the technical traders along the edge and their bands -
    edge_coordinates = build_edge_coordinates(config.number_of_rows, config.number_of_cols,
        config.edge_fraction, rng);
    edge_k = build_edge_bands(config.k, config.edge_band_spread, length(edge_coordinates), rng);

    # (3): the starting grid -
    grid = build_initial_grid(config, rng; custom_grid = initial_grid);

    # (4): the traders that get the second rule. Technical seats are excluded -
    interior_technical = _interior_technical_cells(config, interior_technical_fraction);
    world, agents, rule_major = _build_ca_components(config; rng = rng,
        minority_population = minority_population, excluded = interior_technical);

    # (5): the bands of the technical traders inside the grid, which start in Hold -
    interior_technical_k = Float64[];
    if !isempty(interior_technical)
        interior_technical_k = build_edge_bands(config.k, config.edge_band_spread,
            length(interior_technical), rng);
    end
    _set_edge_states!(grid, interior_technical, fill(1, length(interior_technical)));

    return (edge_coordinates = edge_coordinates, edge_k = edge_k, grid = grid, world = world,
        agents = agents, rule_major = rule_major, interior_technical = interior_technical,
        interior_technical_k = interior_technical_k);
end

"""
    market_layout(config::MyModelBConfiguration; initial_grid::Union{Nothing, Array{Int64,2}} = nothing,
        minority_population::Symbol = :all_sites, interior_technical_fraction::Float64 = 0.0) -> NamedTuple

Return the setup of `simulate(config; ...)` without running the simulation.

### Returns
- A named tuple with `edge_coordinates` and `edge_k` (the technical traders
  along the edge and their band half-widths), `initial_grid` (the starting
  grid), `minor_sites` (the seats that get the second rule), and
  `interior_technical` and `interior_technical_k` (the technical traders inside
  the grid and their band half-widths).
"""
function market_layout(config::MyModelBConfiguration; initial_grid::Union{Nothing, Array{Int64,2}} = nothing,
    minority_population::Symbol = :all_sites, interior_technical_fraction::Float64 = 0.0)

    setup = _market_setup(config; initial_grid = initial_grid, minority_population = minority_population,
        interior_technical_fraction = interior_technical_fraction);

    # The seats whose trader holds the second rule -
    minor_sites = Tuple{Int64,Int64}[];
    if !isnothing(setup.agents)
        for i in eachindex(setup.agents)
            if setup.agents[i].rule.index == config.rule_minor_index
                push!(minor_sites, setup.world.states[i]);
            end
        end
    end

    return (edge_coordinates = setup.edge_coordinates, edge_k = setup.edge_k,
        initial_grid = setup.grid, minor_sites = minor_sites,
        interior_technical = setup.interior_technical,
        interior_technical_k = setup.interior_technical_k);
end

# ---------------------------------------------------------------------------
# Following builders
# ---------------------------------------------------------------------------

"""
    FollowingProtocol(; mode = :none, adoption = 0.0, sources = 1, independent = false,
        replicate = 1, pre = 1000, stop_after = typemax(Int64), persistence = 0.8, lag = 1,
        staggered = false, reverse_advice = false, leader_selection = :random, pool_size = 16)
        -> FollowingProtocol

Build the settings of a following study from keywords. See `FollowingProtocol`
for the meaning of each setting.
"""
function FollowingProtocol(; mode = :none, adoption = 0.0, sources = 1, independent = false,
    replicate = 1, pre = 1000, stop_after = typemax(Int64), persistence = 0.8, lag = 1,
    staggered = false, reverse_advice = false, leader_selection = :random, pool_size = 16)

    return FollowingProtocol(mode, adoption, sources, independent, replicate, pre, stop_after,
        persistence, lag, staggered, reverse_advice, leader_selection, pool_size);
end

"""
    following_population(config, p::FollowingProtocol) -> FollowingPopulation

Choose the possible leaders and the followers of a following study.

### Arguments
- `config`: the settings of the run.
- `p`: the settings of the study.

### Returns
- The population. The possible leaders are drawn first, and the followers are
  drawn from the other interior traders. Both draws use their own random number
  generators, which depend only on the seed and the replicate.
"""
function following_population(config, p::FollowingProtocol)

    # Check the settings -
    if !(p.mode in (:none, :advice, :copy_filled, :copy_desired, :replay_filled, :replay_desired))
        throw(ArgumentError("unknown following mode: $(p.mode)"));
    end
    if !(0 <= p.adoption <= 1)
        throw(ArgumentError("adoption must lie in [0,1]"));
    end
    if !(0 <= p.persistence <= 1)
        throw(ArgumentError("persistence must lie in [0,1]"));
    end
    if !(0 <= p.pre < config.steps)
        throw(ArgumentError("warm-up must precede endpoint"));
    end
    if !(p.stop_after >= 0)
        throw(ArgumentError("stop_after must be nonnegative"));
    end
    if !(p.lag >= 1)
        throw(ArgumentError("copying requires a positive lag"));
    end
    if !(p.replicate >= 0)
        throw(ArgumentError("replicate must be nonnegative"));
    end
    if !(p.leader_selection in (:random, :winners))
        throw(ArgumentError("unknown leader selection"));
    end
    if p.independent == true && p.mode != :advice
        throw(ArgumentError("independent streams require advice"));
    end

    # List the interior seats, column by column -
    linear = LinearIndices((config.number_of_rows, config.number_of_cols));
    ids = Int64[];
    for c in 2:config.number_of_cols-1
        for r in 2:config.number_of_rows-1
            push!(ids, linear[r, c]);
        end
    end
    if !(1 <= p.pool_size <= length(ids))
        throw(ArgumentError("invalid leader pool size"));
    end

    # Draw the possible leaders -
    leader_rng = Xoshiro(following_seed(config.seed, p.replicate, 1));
    leader_order = randperm(leader_rng, length(ids));
    leaders = ids[leader_order[1:p.pool_size]];

    # Draw the followers from the other interior traders. The number of
    # followers is rounded to the nearest integer, and a half rounds to even.
    candidates = setdiff(ids, leaders);
    follower_rng = Xoshiro(following_seed(config.seed, p.replicate, 2));
    permutation = randperm(follower_rng, length(candidates));
    M = round(Int, p.adoption * length(ids), RoundNearest);
    if !(M <= length(candidates))
        throw(ArgumentError("adoption leaves no reserved leader pool"));
    end
    followers = candidates[permutation[1:M]];

    # The number of sources -
    K = p.sources;
    if p.independent == true
        K = M;
    end
    if !(K >= 1) && !(M == 0 && p.independent == true)
        throw(ArgumentError("sources must be positive"));
    end
    if p.independent == false && K > p.pool_size
        throw(ArgumentError("sources exceed the reserved pool"));
    end
    if M > 0 && K > M
        throw(ArgumentError("more sources than followers"));
    end

    # Follower j follows source mod1(j, K), and each source's weight is its share of the followers -
    assignment = Int64[];
    weights = Float64[];
    if M > 0
        for j in 1:M
            push!(assignment, mod1(j, K));
        end
        for k in 1:K
            followers_of_source = 0;
            for j in 1:M
                if assignment[j] == k
                    followers_of_source += 1;
                end
            end
            push!(weights, followers_of_source / M);
        end
    end

    others = setdiff(candidates, followers);
    return FollowingPopulation(ids, leaders, followers, others, assignment, weights);
end

"""
    FollowingObserver(config, p::FollowingProtocol; replay = nothing, masked_states = nothing,
        record_tapes = false, record_states = false) -> FollowingObserver

Build the observer of a following study.

### Arguments
- `config`: the settings of the run.
- `p`: the settings of the study.
- `replay = nothing`: recorded leader orders, with `p.pool_size` rows and
  `config.steps` columns. Required by the replay modes.
- `masked_states = nothing`: recorded follower intentions that the other
  traders see in place of the followers' intentions.
- `record_tapes = false`: if `true`, record the orders of the leaders at every step.
- `record_states = false`: if `true`, record the grid at every step.

### Returns
- The observer. Use a new observer for each run.
"""
function FollowingObserver(config, p::FollowingProtocol; replay = nothing, masked_states = nothing,
    record_tapes = false, record_states = false)

    # Who leads and who follows -
    pop = following_population(config, p);
    n = config.number_of_rows * config.number_of_cols;
    K = p.sources;
    if p.independent == true
        K = length(pop.followers);
    end

    # One random number generator per advice source. With independent advice a
    # source belongs to a follower's seat, so it stays with that trader when the
    # fraction of followers changes.
    source_keys = collect(1:K);
    namespace = 3;
    if p.independent == true
        source_keys = pop.followers;
        namespace = 4;
    end
    rngs = Xoshiro[];
    for key in source_keys
        push!(rngs, Xoshiro(following_seed(config.seed, p.replicate, namespace, key)));
    end
    states = Int8[];
    for rng in rngs
        push!(states, _draw_advice(rng));
    end

    # The lag of each follower -
    delays = fill(p.lag, length(pop.followers));
    if p.staggered == true
        for j in eachindex(pop.followers)
            delays[j] = 1 + mod(j - 1, p.lag);
        end
    end

    # Check the recorded inputs -
    if p.mode in (:replay_filled, :replay_desired) && isnothing(replay)
        throw(ArgumentError("replay mode requires a tape"));
    end
    if !isnothing(replay)
        if size(replay) != (p.pool_size, config.steps)
            throw(DimensionMismatch("replay tape must have pool_size rows and steps columns"));
        end
        for event in replay
            if !(event in (-1, 0, 1))
                throw(ArgumentError("invalid replay event"));
            end
        end
    end
    if !isnothing(masked_states) && size(masked_states) != (n, config.steps)
        throw(DimensionMismatch("masked states must cover the full grid and every step"));
    end
    if !isnothing(masked_states) && !(p.mode in (:advice, :replay_filled, :replay_desired, :none))
        throw(ArgumentError("transmission masking requires fixed sources"));
    end

    # Mark the seats of the followers -
    mask = falses(n);
    for id in pop.followers
        mask[id] = true;
    end

    # Optional recordings -
    desired_tape = nothing;
    filled_tape = nothing;
    if record_tapes == true
        desired_tape = zeros(Int8, p.pool_size, config.steps);
        filled_tape = zeros(Int8, p.pool_size, config.steps);
    end
    state_tape = nothing;
    if record_states == true
        state_tape = zeros(UInt8, n, config.steps);
    end

    trace = MyOrderTrace(config.number_of_rows, config.number_of_cols);
    selected_leaders = collect(1:min(K, p.pool_size));
    desired_history = zeros(Int8, p.pool_size, p.lag);
    filled_history = zeros(Int8, p.pool_size, p.lag);
    trajectory = fill(NaN, config.steps, length(FOLLOWING_TRAJECTORY_COLUMNS));
    return FollowingObserver(p, pop, trace, config, Int64[], mask, rngs, states, selected_leaders, delays,
        desired_history, filled_history, replay, masked_states, desired_tape, filled_tape, state_tape,
        zeros(n), zeros(n), zeros(n), zeros(n), zeros(n), zeros(Int64, n, 6),
        zeros(Int64, n), zeros(Int64, n), trajectory, "", 0, false);
end

# ---------------------------------------------------------------------------
# Open market builders
# ---------------------------------------------------------------------------

"""
    open_rule_table(rule::Int64) -> Vector{Int64}

Write a rule number as its lookup table. The nine entries are the base-3
digits of the rule number, lowest digit first.

### Arguments
- `rule`: the rule number, from `0` to `19682`.

### Returns
- The lookup table. Entry `c + 1` is the next intention of a trader whose four
  neighbors sum to `c`, with Buy = 0, Hold = 1, and Sell = 2.
"""
function open_rule_table(rule::Int64)::Vector{Int64}

    # Check the rule number -
    if rule < 0 || rule >= 3^9
        throw(ArgumentError("rule number must lie in 0:$(3^9 - 1)"));
    end

    # The base-3 digits, lowest digit first -
    return Int64.(digits(rule; base = 3, pad = 9));
end

"""
    interior_selection(L::Int64, fraction::Float64, rng::AbstractRNG) -> Matrix{Bool}

Choose a random set of interior seats on an `L`×`L` grid.

### Arguments
- `L`: number of rows and columns of the grid, including the edge.
- `fraction`: fraction of the interior seats to choose.
- `rng`: random number generator. The function draws one random ordering of the interior seats.

### Returns
- An `L`×`L` matrix that is `true` at the chosen seats. The function chooses
  `round(fraction*(L-2)^2)` seats. Interior seats are numbered down each column.
"""
function interior_selection(L::Int64, fraction::Float64, rng::AbstractRNG)::Matrix{Bool}

    # Initialize -
    selected = fill(false, L, L);
    number_of_interior_seats = (L - 2)^2;
    number_to_choose = round(Int64, fraction * number_of_interior_seats);

    # A random ordering of the interior seats -
    order = randperm(rng, number_of_interior_seats);

    # main loop: mark the first seats of the ordering -
    for k in 1:number_to_choose
        index = order[k];
        row = 2 + (index - 1) % (L - 2);
        col = 2 + (index - 1) ÷ (L - 2);
        selected[row, col] = true;
    end
    return selected;
end

"""
    build(modeltype::Type{MyEntryMix}, data::NamedTuple) -> MyEntryMix

Build the rule that a new player brings into an open market.

### Arguments
- `modeltype`: `MyEntryMix`.
- `data`: a named tuple with the field `kind` and the settings of that kind:
    - `(kind = :seat,)`: the new player takes the rule of its seat.
    - `(kind = :uniform,)`: any of the 19,683 rules, each equally likely.
    - `(kind = :spread, rule = 19280, change = 0.1)`: the rule `rule`, with each
      of its nine responses changed with probability `change`.
    - `(kind = :rules, rules = [19280, 19286], weights = [0.75, 0.25])`: one of
      `rules`, chosen with probabilities proportional to `weights`.

### Returns
- The populated `MyEntryMix`.
"""
function build(modeltype::Type{MyEntryMix}, data::NamedTuple)::MyEntryMix

    # Initialize an entry mix with empty settings -
    model = modeltype();
    model.kind = data.kind;
    model.base = Int64[];
    model.change = 0.0;
    model.tables = Vector{Int64}[];
    model.cumulative = Float64[];

    # The seat rule and the uniform mix need no settings -
    if model.kind == :seat || model.kind == :uniform
        return model;
    end

    # A spread around one base rule -
    if model.kind == :spread
        if data.change < 0.0 || data.change > 1.0
            throw(ArgumentError("change must lie in [0, 1]"));
        end
        model.base = open_rule_table(data.rule);
        model.change = data.change;
        return model;
    end

    # A list of rules with weights -
    if model.kind == :rules
        rules = data.rules;
        weights = data.weights;
        if length(rules) == 0 || length(rules) != length(weights)
            throw(ArgumentError("rules and weights must have the same positive length"));
        end
        for weight in weights
            if weight < 0.0
                throw(ArgumentError("weights must be nonnegative"));
            end
        end
        if sum(weights) <= 0.0
            throw(ArgumentError("at least one weight must be positive"));
        end
        for rule in rules
            push!(model.tables, open_rule_table(rule));
        end
        model.cumulative = cumsum(weights) ./ sum(weights);
        return model;
    end

    throw(ArgumentError("unknown entry mix kind $(model.kind); use :seat, :uniform, :spread, or :rules"));
end

"""
    build(modeltype::Type{MyOpenMarketObserver}, data::NamedTuple) -> MyOpenMarketObserver

Build the open market for one simulation.

### Arguments
- `modeltype`: `MyOpenMarketObserver`.
- `data`: a named tuple. The field `config::MyModelBConfiguration` is required.
  Every other field is optional and has the default shown:
    - `refresh_rate = 0.0`: probability that an interior trader leaves at the start of a regular step.
    - `open_step = 1`: first step with turnover.
    - `contrarian_fraction = 0.0`: fraction of contrarian players.
    - `contrarian_rule = 377`: rule of the contrarian players.
    - `noise_volatility = 0.0`: volatility of the dealer noise (1/√yr).
    - `step_length = 1/(252*390)`: length of one step (yr). The default is one trading minute.
    - `fresh_fraction = 0.0`: fraction of interior traders replaced once by fresh players.
    - `fresh_step = config.steps`: fresh players arrive before step `fresh_step + 1`.
    - `fresh_rule = config.rule_major_index`: rule of the fresh players.
    - `entry = build(MyEntryMix, (kind = :seat,))`: the rule that a new player brings.
    - `entry_step = open_step`: first step at which new players draw from `entry`.
    - `start_from_mix = false`: if `true`, the starting traders draw from `entry` at `open_step`.
    - `track_rule = -1`: a rule number to count among the traders, or `-1` for none.
    - `regular_steps = 390`: steps of regular hours in one day.
    - `closed_steps = 0`: steps with the exchange closed in one day.
    - `closed_activity = 0.05`: while closed, the share of orders that reach the dealer
      and the multiplier of the arrival rate of new players.
    - `closed_attention = 1.0`: while closed, the probability that a trader updates at an update step.
    - `closed_noise = closed_activity`: while closed, the multiplier of the noise variance.
    - `closed_update_every = 1`: while closed, traders update on every `closed_update_every`-th step.
    - `interior_technical_fraction = 0.0`: fraction of interior traders who are technical traders.
      Pass the same value to `simulate`.

### Returns
- The populated `MyOpenMarketObserver`. Each random number generator is seeded
  from `config.seed` plus a fixed offset, so two runs of one starting market
  draw the same numbers.
"""
function build(modeltype::Type{MyOpenMarketObserver}, data::NamedTuple)::MyOpenMarketObserver

    # Read the settings, with their defaults -
    config = data.config;
    refresh_rate = get(data, :refresh_rate, 0.0);
    open_step = get(data, :open_step, 1);
    contrarian_fraction = get(data, :contrarian_fraction, 0.0);
    contrarian_rule = get(data, :contrarian_rule, 377);
    noise_volatility = get(data, :noise_volatility, 0.0);
    step_length = get(data, :step_length, 1 / (252 * 390));
    fresh_fraction = get(data, :fresh_fraction, 0.0);
    fresh_step = get(data, :fresh_step, config.steps);
    fresh_rule = get(data, :fresh_rule, config.rule_major_index);
    entry = get(data, :entry, build(MyEntryMix, (kind = :seat,)));
    entry_step = get(data, :entry_step, open_step);
    start_from_mix = get(data, :start_from_mix, false);
    track_rule = get(data, :track_rule, -1);
    regular_steps = get(data, :regular_steps, 390);
    closed_steps = get(data, :closed_steps, 0);
    closed_activity = get(data, :closed_activity, 0.05);
    closed_attention = get(data, :closed_attention, 1.0);
    closed_noise = get(data, :closed_noise, closed_activity);
    closed_update_every = get(data, :closed_update_every, 1);
    interior_technical_fraction = get(data, :interior_technical_fraction, 0.0);

    # Check the settings -
    if refresh_rate < 0.0 || refresh_rate > 1.0
        throw(ArgumentError("refresh_rate must lie in [0, 1]"));
    end
    if contrarian_fraction < 0.0 || contrarian_fraction > 1.0
        throw(ArgumentError("contrarian_fraction must lie in [0, 1]"));
    end
    if fresh_fraction < 0.0 || fresh_fraction > 1.0
        throw(ArgumentError("fresh_fraction must lie in [0, 1]"));
    end
    if open_step < 1 || open_step > config.steps + 1
        throw(ArgumentError("open_step must lie in 1:steps+1"));
    end
    if fresh_step < 0 || fresh_step > config.steps
        throw(ArgumentError("fresh_step must lie in 0:steps"));
    end
    if noise_volatility < 0.0 || step_length <= 0.0
        throw(ArgumentError("invalid noise settings"));
    end
    if config.number_of_rows != config.number_of_cols
        throw(ArgumentError("square grids only"));
    end
    if entry_step < open_step || entry_step > config.steps + 1
        throw(ArgumentError("entry_step must lie in open_step:steps+1"));
    end
    if regular_steps < 1 || closed_steps < 0 || closed_update_every < 1
        throw(ArgumentError("invalid trading hours"));
    end
    if closed_activity < 0.0 || closed_activity > 1.0 || closed_attention < 0.0 ||
            closed_attention > 1.0 || closed_noise < 0.0 || closed_noise > 1.0
        throw(ArgumentError("invalid trading hours"));
    end
    if start_from_mix == true && entry.kind == :seat
        throw(ArgumentError("start_from_mix needs an entry mix"));
    end

    # The grid size and the seed of this starting market -
    L = config.number_of_rows;
    seed = config.seed;

    # Choose the starting contrarians and the seats of the fresh players -
    starting_contrarians = interior_selection(L, contrarian_fraction, Xoshiro(seed + 40_000));
    is_fresh = interior_selection(L, fresh_fraction, Xoshiro(seed + 20_000));

    # Technical traders inside the grid keep the band rule -
    is_technical = fill(false, L, L);
    for (row, col) in _interior_technical_cells(config, interior_technical_fraction)
        is_technical[row, col] = true;
        starting_contrarians[row, col] = false;
        is_fresh[row, col] = false;
    end

    # The lookup table of the tracked rule, or an empty table -
    tracked_table = Int64[];
    if track_rule >= 0
        tracked_table = open_rule_table(track_rule);
    end

    # Populate the observer: dealer noise -
    model = modeltype();
    model.noise_rng = Xoshiro(seed + 10_000);
    model.step_volatility = noise_volatility * sqrt(step_length);

    # turnover and contrarian players -
    model.turnover_rng = Xoshiro(seed + 30_000);
    model.refresh_rate = refresh_rate;
    model.open_step = open_step;
    model.contrarian_fraction = contrarian_fraction;
    model.contrarian_table = open_rule_table(contrarian_rule);
    model.starting_contrarians = starting_contrarians;
    model.is_contrarian = fill(false, L, L);

    # fresh players and technical traders -
    model.is_fresh = is_fresh;
    model.fresh_step = fresh_step;
    model.fresh_table = open_rule_table(fresh_rule);
    model.is_technical = is_technical;

    # resources of a new player -
    model.cash = config.initial_cash;
    model.shares = config.initial_shares;

    # entry mix -
    model.entry = entry;
    model.entry_rng = Xoshiro(seed + 50_000);
    model.entry_step = entry_step;
    model.start_from_mix = start_from_mix;
    model.start_rng = Xoshiro(seed + 60_000);
    model.has_own_rule = fill(false, L, L);
    model.own_table = zeros(Int64, L, L, 9);
    model.tracked_table = tracked_table;

    # trading hours -
    model.regular_steps = regular_steps;
    model.closed_steps = closed_steps;
    model.closed_activity = closed_activity;
    model.closed_attention = closed_attention;
    model.closed_noise = closed_noise;
    model.closed_update_every = closed_update_every;
    model.session_rng = Xoshiro(seed + 70_000);
    model.attention_rng = Xoshiro(seed + 80_000);
    model.looks = zeros(L, L);
    model.allowed = zeros(L, L);
    model.scratch = zeros(Int64, L, L);

    # records: one row per step and 13 columns -
    model.history = zeros(config.steps, 13);
    model.minimum_cash = Inf;
    model.minimum_shares = typemax(Int64);
    return model;
end

"""
    build_open_market_configuration(; L, pre, post, seed, f, h, baseline_rule, switch_rule) -> MyModelBConfiguration

Build the simulator settings of the open-market studies. Every setting that the
arguments do not name is fixed here.

### Arguments
- `L = 64`: number of rows and columns of the grid, including the edge.
- `pre = 1000`: steps before the rule switch.
- `post = 3000`: steps after the rule switch.
- `seed = 1`: seed of the starting market.
- `f = 0.20`: fraction of interior traders who receive the switch rule.
- `h = 100.0`: dealer depth, the dealer's starting shares per trader.
- `baseline_rule = 19280`: rule of every interior trader before the switch.
- `switch_rule = 19286`: rule of the switched traders after the switch.

### Returns
- A `MyModelBConfiguration` with `pre + post` steps. Each trader starts with
  1,000 USD and 10 shares, and the starting share price is 100 USD/share.
"""
function build_open_market_configuration(; L::Int64 = 64, pre::Int64 = 1000, post::Int64 = 3000,
    seed::Int64 = 1, f::Float64 = 0.20, h::Float64 = 100.0, baseline_rule::Int64 = 19280,
    switch_rule::Int64 = 19286)::MyModelBConfiguration

    # The fixed settings of the open-market studies -
    config = build(MyModelBConfiguration, (
        number_of_rows = L,
        number_of_cols = L,
        steps = pre + post,
        seed = seed,
        λ = 0.02,
        k = 1.0,
        minority_fraction = f,
        edge_band_spread = 0.5,
        cost_basis_rule = false,
        initial_cash = 1000.0,
        initial_shares = 10,
        P0 = 100.0,
        market_maker_capacity = h,
        initial_condition = :balanced_perturbation,
    ));

    # The two rules -
    config.rule_major_index = baseline_rule;
    config.rule_minor_index = switch_rule;
    return config;
end

"""
    build_reserve_dealer(config, n_traders::Int64) -> MyMarketMaker

Build the dealer for reserve clearing.

### Arguments
- `config`: the simulator settings. `config.market_maker_capacity` is the dealer
  depth `h`, the dealer's starting shares per trader, and `config.P0` is the
  starting share price (USD/share).
- `n_traders`: the number of traders.

### Returns
- A dealer with `H = round(h*n_traders)` shares and `P0*H` cash, so that its
  quoted price, cash divided by shares, starts at `P0`. A dealer with shares
  always keeps at least one share. It cannot borrow cash or sell shares short.
"""
function build_reserve_dealer(config, n_traders::Int64)

    # Check the dealer depth -
    h = config.market_maker_capacity;
    if !(isfinite(h) && h >= 0)
        throw(ArgumentError("reserve clearing requires finite nonnegative reserves"));
    end

    # The dealer's starting shares -
    H = round(Int64, h * n_traders);
    if h > 0 && H < 1
        throw(ArgumentError("positive reserves must contain at least one share"));
    end

    # A dealer with shares keeps at least one share -
    minimum_inventory = 1;
    if H == 0
        minimum_inventory = 0;
    end
    return MyMarketMaker(config.P0 * H, H, config.P0 * H, H, minimum_inventory, typemax(Int64), 0.0, false);
end
