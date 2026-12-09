# OpenMarket.jl — the open market, as an observer on the simulator.
#
# The types are in Types.jl (MyEntryMix, MyOpenMarketObserver) and the builders
# are in Factory.jl. This file holds what the open market does at each step:
#
#   1. Dealer noise. The dealer's cash is multiplied by a lognormal factor.
#   2. Turnover. Each interior trader leaves with probability refresh_rate at
#      the start of a step. A new player takes the seat with the starting cash
#      and shares, and keeps the seat's intention.
#   3. Contrarian players. Some traders take their next intention from the
#      contrarian rule in place of the rule of their seat.
#   4. Fresh players. Once, a fraction of the interior traders is replaced by
#      players with the starting cash and shares who follow their own rule.
#   5. Entry mix. A new player brings its own rule, drawn from MyEntryMix.
#   6. Trading hours. A day is regular_steps steps of regular hours followed by
#      closed_steps steps with the exchange closed. While the exchange is
#      closed, fewer orders reach the dealer, fewer players arrive, the noise
#      is smaller, and traders update their intentions less often.
#   7. Technical traders inside the grid keep the band rule of the edge traders.
#
# The simulator calls four functions of the observer, in this order, at every
# step: market_before_step!, market_execute!, market_after_execution!, and
# market_ca_step. With every mechanism off, a run equals the run with no observer.
#
# The random streams use the seed offsets of the CHEME 5660 lecture on Wolfram
# markets, so a run here equals the lecture's run of the same starting market.
using Random # rand, randn, rand!
using SHA # sha256, for array_digest

"""
The trading day chosen for the paper: 390 one-minute steps of regular hours and
1,050 steps with the exchange closed. While the exchange is closed, 5% of orders
reach the dealer, new players arrive at 5% of the regular rate, the dealer noise
has 10% of its regular variance, and all traders update their intentions
together on every 10th step.
"""
const PAPER_TRADING_HOURS = (regular_steps = 390, closed_steps = 1050, closed_activity = 0.05,
    closed_noise = 0.1, closed_update_every = 10);

"""
    market_supports_interior_technical(observer::MyOpenMarketObserver) -> Bool

Tell the simulator that the open market keeps technical traders inside the grid
on the band rule.
"""
function market_supports_interior_technical(observer::MyOpenMarketObserver)::Bool
    return true;
end

"""
    regular_hours(observer::MyOpenMarketObserver, t::Int64) -> Bool

Say whether step `t` falls in regular hours.

### Arguments
- `observer`: the open market.
- `t`: the step, counted from `1`.

### Returns
- `true` in regular hours and `false` while the exchange is closed. With
  `closed_steps == 0` the exchange never closes.
"""
function regular_hours(observer::MyOpenMarketObserver, t::Int64)::Bool

    # The exchange never closes -
    if observer.closed_steps == 0
        return true;
    end

    # The position of step t within its day, counted from zero -
    steps_per_day = observer.regular_steps + observer.closed_steps;
    step_of_day = mod(t - 1, steps_per_day);
    return step_of_day < observer.regular_steps;
end

"""
    draw_table!(table::AbstractVector{Int64}, mix::MyEntryMix, rng::AbstractRNG)

Draw the rule of one new player and write its lookup table into `table`.

### Arguments
- `table`: nine entries, overwritten with the lookup table of the new player.
- `mix`: the entry mix. Its kind must be `:uniform`, `:spread`, or `:rules`.
- `rng`: random number generator of the entry mix.

### Returns
- `nothing`. The function changes `table`.
"""
function draw_table!(table::AbstractVector{Int64}, mix::MyEntryMix, rng::AbstractRNG)

    # Any of the 19,683 rules, each equally likely -
    if mix.kind == :uniform
        rule = rand(rng, 0:3^9-1);
        table .= digits(rule; base = 3, pad = 9);
        return nothing;
    end

    # The base rule, with each response changed with probability change -
    if mix.kind == :spread
        for k in 1:9
            if rand(rng) < mix.change
                # A changed response becomes one of the other two intentions -
                table[k] = (mix.base[k] + rand(rng, 1:2)) % 3;
            else
                table[k] = mix.base[k];
            end
        end
        return nothing;
    end

    # One of the listed rules: the first whose cumulative probability reaches the draw -
    if mix.kind == :rules
        index = searchsortedfirst(mix.cumulative, rand(rng));
        index = min(index, length(mix.tables));
        table .= mix.tables[index];
        return nothing;
    end

    throw(ArgumentError("the seat rule needs no table"));
end

"""
    _has_table(own_table::Array{Int64,3}, row::Int64, col::Int64, table::Vector{Int64}) -> Bool

Say whether the trader in seat `(row, col)` holds the lookup table `table`.
"""
function _has_table(own_table::Array{Int64,3}, row::Int64, col::Int64, table::Vector{Int64})::Bool
    for k in 1:9
        if own_table[row, col, k] != table[k]
            return false;
        end
    end
    return true;
end

"""
    _record_trader_resources!(observer::MyOpenMarketObserver, t::Int64, books::MyAgentBooks, price::Float64)

Record the fraction of interior traders with no shares (history column 6) and
the fraction with less cash than the share price (column 7), before step `t`
adds anything.
"""
function _record_trader_resources!(observer::MyOpenMarketObserver, t::Int64, books::MyAgentBooks, price::Float64)

    # Initialize -
    nrows, ncols = size(books.cash);
    number_of_interior_traders = (nrows - 2) * (ncols - 2);
    no_shares = 0;
    cash_below_price = 0;

    # main loop: count over the interior seats -
    for col in 2:ncols-1
        for row in 2:nrows-1
            if books.shares[row, col] == 0
                no_shares += 1;
            end
            if books.cash[row, col] < price
                cash_below_price += 1;
            end
        end
    end
    observer.history[t, 6] = no_shares / number_of_interior_traders;
    observer.history[t, 7] = cash_below_price / number_of_interior_traders;
    return nothing;
end

"""
    _apply_dealer_noise!(observer::MyOpenMarketObserver, t::Int64, dealer::MyMarketMaker, regular::Bool)

Multiply the dealer's cash by a lognormal factor. The quoted share price is the
dealer's cash divided by its shares, so the noise moves the price. While the
exchange is closed, the variance of the log noise is multiplied by
`closed_noise`. Records the log noise (history column 4) and the cash added
(column 5).
"""
function _apply_dealer_noise!(observer::MyOpenMarketObserver, t::Int64, dealer::MyMarketMaker, regular::Bool)

    # No noise -
    if observer.step_volatility <= 0.0
        return nothing;
    end

    # The multiplier of the noise variance at this step -
    variance_multiplier = 1.0;
    if regular == false
        variance_multiplier = observer.closed_noise;
    end

    # Draw the log noise and apply it to the dealer's cash -
    x = observer.step_volatility * sqrt(variance_multiplier) * randn(observer.noise_rng);
    cash_before = dealer.cash;
    dealer.cash = dealer.cash * exp(x);
    observer.history[t, 4] = x;
    observer.history[t, 5] = dealer.cash - cash_before;
    return nothing;
end

"""
    _start_open_market!(observer::MyOpenMarketObserver)

At `open_step`, seat the starting contrarians. With `start_from_mix`, every
starting trader who is not a technical trader also draws its rule from the
entry mix.
"""
function _start_open_market!(observer::MyOpenMarketObserver)

    # The starting contrarians -
    copyto!(observer.is_contrarian, observer.starting_contrarians);
    if observer.start_from_mix == false
        return nothing;
    end

    # main loop: each starting trader draws its rule -
    nrows, ncols = size(observer.is_contrarian);
    for col in 2:ncols-1
        for row in 2:nrows-1
            if observer.is_technical[row, col] == true
                continue;
            end
            observer.has_own_rule[row, col] = true;
            draw_table!(view(observer.own_table, row, col, :), observer.entry, observer.start_rng);
        end
    end
    return nothing;
end

"""
    _give_starting_resources!(observer::MyOpenMarketObserver, t::Int64, books::MyAgentBooks, row::Int64, col::Int64, price::Float64)

Give the seat `(row, col)` the cash and shares of a new player. Records one
replaced player (history column 1), the cash added (column 2), and the shares
added (column 3).
"""
function _give_starting_resources!(observer::MyOpenMarketObserver, t::Int64, books::MyAgentBooks,
    row::Int64, col::Int64, price::Float64)

    observer.history[t, 1] += 1;
    observer.history[t, 2] += observer.cash - books.cash[row, col];
    observer.history[t, 3] += observer.shares - books.shares[row, col];
    books.cash[row, col] = observer.cash;
    books.shares[row, col] = observer.shares;
    books.avg_cost[row, col] = price;
    return nothing;
end

"""
    _replace_leaving_traders!(observer::MyOpenMarketObserver, t::Int64, books::MyAgentBooks, price::Float64, regular::Bool)

Turnover at the start of step `t`. Each interior trader leaves with probability
`refresh_rate`, or `refresh_rate*closed_activity` while the exchange is closed.
A new player takes the seat with the starting cash and shares and keeps the
seat's intention. The new player can be a contrarian, and from `entry_step` on
it draws its rule from the entry mix. A new player in the seat of a technical
trader is again a technical trader.
"""
function _replace_leaving_traders!(observer::MyOpenMarketObserver, t::Int64, books::MyAgentBooks,
    price::Float64, regular::Bool)

    # No turnover, or the market has not opened yet -
    if observer.refresh_rate <= 0.0 || t < observer.open_step
        return nothing;
    end

    # The probability that one trader leaves at this step -
    arrival_multiplier = 1.0;
    if regular == false
        arrival_multiplier = observer.closed_activity;
    end
    leave_probability = observer.refresh_rate * arrival_multiplier;

    # main loop: one draw per interior seat -
    nrows, ncols = size(books.cash);
    for col in 2:ncols-1
        for row in 2:nrows-1

            # The trader stays -
            if rand(observer.turnover_rng) >= leave_probability
                continue;
            end

            # A new player takes the seat -
            _give_starting_resources!(observer, t, books, row, col, price);

            # Is the new player a contrarian? The draw is made for every new player -
            contrarian_draw = rand(observer.turnover_rng);
            is_contrarian = false;
            if contrarian_draw < observer.contrarian_fraction && observer.is_technical[row, col] == false
                is_contrarian = true;
            end
            observer.is_contrarian[row, col] = is_contrarian;

            # Does the new player bring its own rule? -
            brings_own_rule = false;
            if observer.entry.kind != :seat && t >= observer.entry_step && observer.is_technical[row, col] == false
                brings_own_rule = true;
            end
            observer.has_own_rule[row, col] = brings_own_rule;
            if brings_own_rule == true
                draw_table!(view(observer.own_table, row, col, :), observer.entry, observer.entry_rng);
            end
        end
    end
    return nothing;
end

"""
    _seat_fresh_players!(observer::MyOpenMarketObserver, t::Int64, books::MyAgentBooks, price::Float64)

Fresh players arrive once, before step `fresh_step + 1`. Each chosen seat
receives the starting cash and shares.
"""
function _seat_fresh_players!(observer::MyOpenMarketObserver, t::Int64, books::MyAgentBooks, price::Float64)

    # Fresh players arrive at one step only -
    if t != observer.fresh_step + 1
        return nothing;
    end

    # main loop: over every seat, down each column -
    nrows, ncols = size(observer.is_fresh);
    for col in 1:ncols
        for row in 1:nrows
            if observer.is_fresh[row, col] == true
                _give_starting_resources!(observer, t, books, row, col, price);
            end
        end
    end
    return nothing;
end

"""
    _count_players!(observer::MyOpenMarketObserver, t::Int64)

Record the number of contrarian players (history column 8), the number of
traders who brought their own rule (column 9), and the number who brought the
tracked rule (column 10), after the arrivals of step `t`.
"""
function _count_players!(observer::MyOpenMarketObserver, t::Int64)

    observer.history[t, 8] = count(observer.is_contrarian);
    observer.history[t, 9] = count(observer.has_own_rule);

    # No rule is tracked -
    if isempty(observer.tracked_table) == true
        return nothing;
    end

    # main loop: count the interior traders who brought the tracked rule -
    nrows, ncols = size(observer.has_own_rule);
    tracked = 0;
    for col in 2:ncols-1
        for row in 2:nrows-1
            if observer.has_own_rule[row, col] == true &&
                    _has_table(observer.own_table, row, col, observer.tracked_table) == true
                tracked += 1;
            end
        end
    end
    observer.history[t, 10] = tracked;
    return nothing;
end

"""
    market_before_step!(observer::MyOpenMarketObserver, t, grid, books, price, mu, sigma, dealer)

The simulator calls this function at the start of step `t`, before orders
execute. The open market records the traders' resources, applies the dealer
noise, replaces the traders who leave, and seats the fresh players.

### Arguments
- `observer`: the open market.
- `t`: the step.
- `grid`: intentions of all traders (Buy = 0, Hold = 1, Sell = 2). Not changed here.
- `books`: cash and shares of every trader. New players change them.
- `price`: the quoted share price before the step (USD/share).
- `mu`, `sigma`: the technical traders' reference price and band width. Not used here.
- `dealer`: the dealer. The noise changes its cash.

### Returns
- `nothing`.
"""
function market_before_step!(observer::MyOpenMarketObserver, t, grid, books, price, mu, sigma, dealer)

    # Is the exchange open at this step? -
    regular = regular_hours(observer, t);
    if regular == true
        observer.history[t, 11] = 1.0;
    else
        observer.history[t, 11] = 0.0;
    end

    # The state that the previous step left behind, before anything is added -
    _record_trader_resources!(observer, t, books, price);

    # Noise in the dealer's cash moves the quoted price -
    _apply_dealer_noise!(observer, t, dealer, regular);

    # The market opens -
    if t == observer.open_step
        _start_open_market!(observer);
    end

    # Players leave and arrive -
    _replace_leaving_traders!(observer, t, books, price, regular);
    _seat_fresh_players!(observer, t, books, price);
    _count_players!(observer, t);
    return nothing;
end

"""
    market_execute!(observer::MyOpenMarketObserver, books, grid, edges, states, price;
        market_maker, cost_basis_rule, seed, step, trace) -> NamedTuple

The simulator calls this function to execute the orders of one step. In regular
hours every order goes to the dealer. While the exchange is closed, each order
goes with probability `closed_activity`. A trader whose order is held back keeps
its intention.

### Arguments
- `observer`: the open market.
- `books`: cash and shares of every trader.
- `grid`: intentions of all traders.
- `edges`: seats of the technical traders along the edge.
- `states`: intentions of the technical traders along the edge.
- `price`: the quoted share price before the step (USD/share).
- `market_maker`, `cost_basis_rule`, `seed`, `step`, `trace`: passed to `execute_reserve_orders!`.

### Returns
- The counts and prices that `execute_reserve_orders!` returns.
"""
function market_execute!(observer::MyOpenMarketObserver, books, grid, edges, states, price;
    market_maker, cost_basis_rule, seed, step, trace)

    # Regular hours: every order goes to the dealer -
    if regular_hours(observer, step) == true
        return execute_reserve_orders!(books, grid, edges, states, price; market_maker = market_maker,
            cost_basis_rule = cost_basis_rule, seed = seed, step = step, trace = trace);
    end

    # One draw per seat and per edge trader, whatever the intention, so that
    # two runs of one starting market hold back the same seats -
    rand!(observer.session_rng, observer.allowed);
    edge_draws = rand(observer.session_rng, length(states));

    # Interior orders that do not reach the dealer become Hold in a copy of the grid -
    copyto!(observer.scratch, grid);
    nrows, ncols = size(grid);
    held_back = 0;
    for col in 2:ncols-1
        for row in 2:nrows-1
            if grid[row, col] != 1 && observer.allowed[row, col] >= observer.closed_activity
                observer.scratch[row, col] = 1;
                held_back += 1;
            end
        end
    end

    # The same for the technical traders along the edge -
    sent_states = copy(states);
    for i in eachindex(states)
        if states[i] != 1 && edge_draws[i] >= observer.closed_activity
            sent_states[i] = 1;
            held_back += 1;
        end
    end
    observer.history[step, 12] = held_back;

    # Execute the orders that reach the dealer -
    return execute_reserve_orders!(books, observer.scratch, edges, sent_states, price; market_maker = market_maker,
        cost_basis_rule = cost_basis_rule, seed = seed, step = step, trace = trace);
end

"""
    market_after_execution!(observer::MyOpenMarketObserver, t, grid, books, price, counts, dealer)

The simulator calls this function after the orders of step `t` execute. The
open market records the smallest cash and share balance of any trader, to
check that no trader borrowed cash or sold shares it did not own.
"""
function market_after_execution!(observer::MyOpenMarketObserver, t, grid, books, price, counts, dealer)
    observer.minimum_cash = min(observer.minimum_cash, minimum(books.cash));
    observer.minimum_shares = min(observer.minimum_shares, minimum(books.shares));
    return nothing;
end

"""
    market_ca_step(observer::MyOpenMarketObserver, t, grid, world, agents, major) -> Matrix{Int64}

The simulator calls this function to update the intentions at step `t`. Every
trader first takes its next intention from the rule of its seat. The traders
who brought their own rule, the contrarian players, and the fresh players then
take it from their own lookup table. While the exchange is closed, a trader who
does not update keeps its intention.

### Arguments
- `observer`: the open market.
- `t`: the step.
- `grid`: intentions of all traders before the update.
- `world`, `agents`, `major`: the grid, the traders, and the baseline rule of the simulator.

### Returns
- The intentions after the update.
"""
function market_ca_step(observer::MyOpenMarketObserver, t, grid, world, agents, major)

    # The rule of each seat -
    next = _ca_step(grid, world, agents, major);
    nrows, ncols = size(grid);

    # Are the fresh players in the market yet? -
    fresh_active = false;
    if t >= observer.fresh_step && any(observer.is_fresh) == true
        fresh_active = true;
    end

    # main loop: traders with their own lookup table. A later table replaces an earlier one -
    for row in 2:nrows-1
        for col in 2:ncols-1
            own = observer.has_own_rule[row, col];
            contrarian = observer.is_contrarian[row, col];
            fresh = false;
            if fresh_active == true && observer.is_fresh[row, col] == true
                fresh = true;
            end
            if own == false && contrarian == false && fresh == false
                continue;
            end

            # The sum of the four neighbors' intentions picks the response -
            neighbor_sum = grid[row, col-1] + grid[row, col+1] + grid[row-1, col] + grid[row+1, col];
            if own == true
                next[row, col] = observer.own_table[row, col, neighbor_sum+1];
            end
            if contrarian == true
                next[row, col] = observer.contrarian_table[neighbor_sum+1];
            end
            if fresh == true
                next[row, col] = observer.fresh_table[neighbor_sum+1];
            end
        end
    end

    # In regular hours, or with no slowdown, every trader updates -
    if regular_hours(observer, t) == true
        return next;
    end
    if observer.closed_attention >= 1.0 && observer.closed_update_every <= 1
        return next;
    end

    # Closed steps are counted from the close. All traders wait between update steps -
    steps_per_day = observer.regular_steps + observer.closed_steps;
    closed_step = mod(t - 1, steps_per_day) - observer.regular_steps + 1;
    waiting = false;
    if closed_step % observer.closed_update_every != 0
        waiting = true;
    end

    # One draw per seat, whatever its intention. A trader who does not update keeps its intention -
    rand!(observer.attention_rng, observer.looks);
    kept = 0;
    for col in 2:ncols-1
        for row in 2:nrows-1
            if waiting == true || observer.looks[row, col] >= observer.closed_attention
                next[row, col] = grid[row, col];
                kept += 1;
            end
        end
    end
    observer.history[t, 13] = kept;
    return next;
end

"""
    array_digest(x::AbstractArray) -> String

The SHA-256 hash of the bytes of `x`, as a hexadecimal string. Two arrays have
the same digest only if every entry is identical.
"""
function array_digest(x::AbstractArray)::String
    bytes = reinterpret(UInt8, vec(x));
    return bytes2hex(sha256(bytes));
end

"""
    checked_open_run(config::MyModelBConfiguration, settings::NamedTuple;
        pre, boundary, switched, snapshot_steps) -> NamedTuple

Run one market and check its books.

### Arguments
- `config`: the simulator settings, from `build_open_market_configuration`.
- `settings`: the open-market settings, as `build(MyOpenMarketObserver, ...)`
  takes them, without `config`. An empty named tuple `(;)` gives a closed market.
- `pre`: steps before the rule switch.
- `boundary = :hold`: `:hold` holds the technical traders in Hold; `:endogenous` lets them respond to the price.
- `switched = true`: if `false`, the run is the control with no rule switch.
- `snapshot_steps = [pre]`: steps at which the grid of intentions is saved.

### Returns
- `(result, observer, cash_error, product_error)`: the simulation result, the
  open market with its records, the largest cash imbalance (USD), and the
  largest error of the dealer's reserve product (in logs).

### Checks
The function stops with an error if any check fails:
- cash is conserved, once the cash that new players bring and the dealer noise are subtracted;
- shares are conserved, once the shares that new players bring are subtracted;
- the dealer's cash times its shares changes only through the noise;
- the quoted price equals the dealer's cash divided by its shares;
- no trader ever holds negative cash or negative shares.
"""
function checked_open_run(config::MyModelBConfiguration, settings::NamedTuple; pre::Int64,
    boundary::Symbol = :hold, switched::Bool = true, snapshot_steps::Vector{Int64} = [pre])::NamedTuple

    # Build the open market -
    observer = build(MyOpenMarketObserver, merge((config = config,), settings));
    interior_technical_fraction = get(settings, :interior_technical_fraction, 0.0);

    # The control never activates the switch rule -
    activation_step = config.steps + 1;
    if switched == true
        activation_step = pre + 1;
    end

    # Run the market -
    result = simulate(config; clearing = :reserve, minority_population = :interior, boundary_mode = boundary,
        rule_activation_step = activation_step, observer = observer, snapshot_steps = snapshot_steps,
        verbose = false, interior_technical_fraction = interior_technical_fraction);
    history = observer.history;

    # Cash ledger: traders plus dealer, less what new players and the noise added -
    cash = result.total_cash .+ result.market_maker_cash;
    cash_error = maximum(abs.(cash[2:end] .- cash[1] .- cumsum(history[:, 2] .+ history[:, 5])));
    if cash_error >= max(1e-5, maximum(abs.(cash)) * 1e-11)
        error("cash ledger: $(cash_error)");
    end

    # Share ledger: traders plus dealer, less what new players added -
    shares = result.total_shares .+ result.market_maker_inventory;
    share_error = maximum(abs.(shares[2:end] .- shares[1] .- cumsum(history[:, 3])));
    if share_error != 0
        error("share ledger: $(share_error)");
    end

    # The dealer's cash times its shares changes only through the noise -
    product = result.market_maker_cash .* result.market_maker_inventory;
    product_error = maximum(abs.(log.(product[2:end] ./ product[1]) .- cumsum(history[:, 4])));
    if product_error >= 1e-8
        error("dealer reserve product: $(product_error)");
    end

    # The quoted price is the dealer's cash divided by its shares -
    if !(result.prices ≈ result.market_maker_cash ./ result.market_maker_inventory)
        error("the quoted price is not the dealer's cash divided by its shares");
    end
    for price in result.prices
        if isfinite(price) == false || price <= 0.0
            error("a quoted price is not positive and finite");
        end
    end

    # No trader borrowed cash or sold shares it did not own -
    if observer.minimum_cash < -1e-9 || observer.minimum_shares < 0
        error("a trader held negative cash or negative shares");
    end
    return (result = result, observer = observer, cash_error = cash_error, product_error = product_error);
end
