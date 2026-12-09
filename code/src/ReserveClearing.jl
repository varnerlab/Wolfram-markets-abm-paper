# ReserveClearing.jl — one execution price per step against the dealer's reserves.
#
# The dealer holds cash C and Q shares. In one step, traders buy x shares net
# (buys minus sells) from the dealer, all at the single execution price
# C/(Q - x). After the trade the dealer holds Q - x shares and C*Q/(Q - x)
# cash, so its cash times its shares is unchanged. The new quoted price is the
# dealer's cash divided by its shares.

"""
    _collect_order!(buyers, sellers, trace, linear, row, col, state)

Add the order of one trader to the list of buyers or the list of sellers.

### Arguments
- `buyers`, `sellers`: the lists to extend. Each entry is `(row, col, linear index)`.
- `trace`: an optional record of the orders, or `nothing`.
- `linear`: the linear indices of the grid.
- `row`, `col`: the seat of the trader.
- `state`: the intention of the trader (Buy = 0, Hold = 1, Sell = 2).

### Returns
- `nothing`. A trader in Hold places no order.
"""
function _collect_order!(buyers::Vector{NTuple{3,Int64}}, sellers::Vector{NTuple{3,Int64}},
    trace::Union{Nothing,MyOrderTrace}, linear::LinearIndices, row::Int64, col::Int64, state::Int64)

    # +1 is an order to buy, -1 an order to sell, 0 no order -
    order = compute_desired_order(state);
    if !isnothing(trace)
        trace.desired[row, col] = order;
    end
    if order == 0
        return nothing;
    end

    entry = (Int64(row), Int64(col), Int64(linear[row, col]));
    if order == 1
        push!(buyers, entry);
    else
        push!(sellers, entry);
    end
    return nothing;
end

"""
    _can_buy(books::MyAgentBooks, buyer::NTuple{3,Int64}, price::Float64) -> Bool

Say whether a buyer has enough cash to buy one share at `price`.
"""
function _can_buy(books::MyAgentBooks, buyer::NTuple{3,Int64}, price::Float64)::Bool
    return books.cash[buyer[3]] >= price;
end

"""
    _can_sell(books::MyAgentBooks, seller::NTuple{3,Int64}, price::Float64, cost_basis_rule::Bool) -> Bool

Say whether a seller can sell one share at `price`. The seller needs at least
one share. With the cost-basis rule, the price must also be above the seller's
average cost.
"""
function _can_sell(books::MyAgentBooks, seller::NTuple{3,Int64}, price::Float64, cost_basis_rule::Bool)::Bool
    if books.shares[seller[3]] < 1
        return false;
    end
    if cost_basis_rule == true && !(price > books.avg_cost[seller[3]])
        return false;
    end
    return true;
end

"""
    _excess_demand(books, buyers, sellers, cash, inventory, x, cost_basis_rule) -> Int64

The number of buyers who can buy minus the number of sellers who can sell, at
the price the dealer would charge for a net trade of `x` shares.

### Arguments
- `books`: cash and shares of every trader.
- `buyers`, `sellers`: the traders who want to buy and to sell.
- `cash`, `inventory`: the dealer's cash and shares before the step.
- `x`: a candidate net trade, trader buys minus trader sells.
- `cost_basis_rule`: if `true`, a seller sells only above its average cost.

### Returns
- Eligible buyers minus eligible sellers at the price `cash/(inventory - x)`.
"""
function _excess_demand(books::MyAgentBooks, buyers::Vector{NTuple{3,Int64}}, sellers::Vector{NTuple{3,Int64}},
    cash::Float64, inventory::Int64, x::Int64, cost_basis_rule::Bool)::Int64

    candidate_price = cash / (inventory - x);
    candidate_buys = 0;
    for buyer in buyers
        if _can_buy(books, buyer, candidate_price) == true
            candidate_buys += 1;
        end
    end
    candidate_sells = 0;
    for seller in sellers
        if _can_sell(books, seller, candidate_price, cost_basis_rule) == true
            candidate_sells += 1;
        end
    end
    return candidate_buys - candidate_sells;
end

"""
    execute_reserve_orders!(books, grid, edges, states, last_price;
        market_maker, cost_basis_rule, seed, step, trace) -> NamedTuple

Execute the orders of one step at a single price against the dealer's reserves.

### Arguments
- `books`: cash and shares of every trader. Changed by the trades.
- `grid`: intentions of all traders (Buy = 0, Hold = 1, Sell = 2).
- `edges`: seats of the technical traders along the edge.
- `states`: intentions of the technical traders along the edge.
- `last_price`: the quoted share price before the step (USD/share).
- `market_maker`: the dealer, from `build_reserve_dealer`. Changed by the trades.
- `cost_basis_rule = false`: if `true`, a seller sells only above its average cost.
- `seed = 0`, `step = 1`: keys of the ordering used when not every eligible order can be filled.
- `trace = nothing`: an optional record of the desired, eligible, and filled orders.

### Returns
- A named tuple with the numbers of executed buys and sells, the buys and
  sells that the traders could not afford (`suppressed_*`), the eligible orders
  that were not filled (`market_maker_rejected_*`), the `execution_price`, and
  the `next_price` that the dealer quotes after the step.

### Method
The function finds the net trade `x`, trader buys minus trader sells, at which
the eligible orders support that trade at the price `C/(Q - x)`. The dealer's
cash times its shares is the same before and after the step.
"""
function execute_reserve_orders!(books::MyAgentBooks, grid::Array{Int64,2},
    edges::Vector{Tuple{Int64,Int64}}, states::Vector{Int64}, last_price::Float64;
    market_maker::MyMarketMaker, cost_basis_rule::Bool = false,
    seed::Int64 = 0, step::Int64 = 1, trace::Union{Nothing,MyOrderTrace} = nothing)

    # Check the dealer -
    dealer = market_maker;
    if dealer.unlimited == true
        throw(ArgumentError("reserve dealer cannot borrow or short"));
    end
    if dealer.max_inventory != typemax(Int64)
        throw(ArgumentError("use build_reserve_dealer"));
    end

    # Zero dealer depth: only opposing trader orders match, and the price stays -
    if dealer.initial_inventory == 0
        no_dealer = MyMarketMaker(0.0, 0, 0.0, 0, 0, 0, 0.0, false);
        counts = execute_orders!(books, grid, edges, states, last_price; market_maker = no_dealer,
            cost_basis_rule = cost_basis_rule, seed = seed, step = step, trace = trace);
        return merge(counts, (execution_price = last_price, next_price = last_price));
    end
    if !(dealer.cash > 0 && dealer.inventory >= 1)
        error("nonpositive reserve");
    end

    # Clear the optional record of orders -
    if !isnothing(trace)
        for buffer in (trace.desired, trace.eligible, trace.filled)
            if size(buffer) != size(grid)
                throw(DimensionMismatch("order trace dimensions"));
            end
            fill!(buffer, 0);
        end
    end

    # Collect the orders: the interior traders down each column, then the edge traders -
    buyers = NTuple{3,Int64}[];
    sellers = NTuple{3,Int64}[];
    linear = LinearIndices(grid);
    nrows, ncols = size(grid);
    for col in 2:ncols-1
        for row in 2:nrows-1
            _collect_order!(buyers, sellers, trace, linear, row, col, grid[row, col]);
        end
    end
    for i in eachindex(edges)
        row, col = edges[i];
        _collect_order!(buyers, sellers, trace, linear, row, col, states[i]);
    end

    # The dealer's reserves before the step -
    cash = dealer.cash;
    inventory = dealer.inventory;

    # Net buying (+1), net selling (-1), or balance (0) at the standing price -
    initial_excess = _excess_demand(books, buyers, sellers, cash, inventory, 0, cost_basis_rule);
    direction = sign(initial_excess);

    # The largest net trade that the orders support. Excess demand falls as the
    # net trade grows, so we search between zero and the initial excess. The
    # dealer keeps at least one share.
    lo = 0;
    hi = -initial_excess;
    if direction > 0
        hi = min(initial_excess, inventory - 1);
    end
    while lo < hi
        mid = lo + (hi - lo + 1) ÷ 2;
        excess_at_mid = _excess_demand(books, buyers, sellers, cash, inventory, direction * mid, cost_basis_rule);
        if direction * excess_at_mid >= mid
            lo = mid;
        else
            hi = mid - 1;
        end
    end
    net = direction * lo;
    price = cash / (inventory - net);

    # The orders that the traders can afford at the execution price -
    eligible_buyers = NTuple{3,Int64}[];
    for buyer in buyers
        if _can_buy(books, buyer, price) == true
            push!(eligible_buyers, buyer);
        end
    end
    eligible_sellers = NTuple{3,Int64}[];
    for seller in sellers
        if _can_sell(books, seller, price, cost_basis_rule) == true
            push!(eligible_sellers, seller);
        end
    end
    B = length(eligible_buyers);
    S = length(eligible_sellers);

    # How many buys and sells are filled. The short side is filled completely -
    fill_buys = B;
    fill_sells = B - net;
    if direction >= 0
        fill_buys = S + net;
        fill_sells = S;
    end
    if !(0 <= fill_buys <= B && 0 <= fill_sells <= S)
        error("infeasible reserve auction");
    end
    if !isnothing(trace)
        for buyer in eligible_buyers
            trace.eligible[buyer[3]] = 1;
        end
        for seller in eligible_sellers
            trace.eligible[seller[3]] = -1;
        end
    end

    # When only some eligible orders are filled, a keyed ordering decides which -
    if 0 < fill_buys < B
        _rank_for_rationing!(eligible_buyers, seed, step, 1);
    end
    if 0 < fill_sells < S
        _rank_for_rationing!(eligible_sellers, seed, step, -1);
    end

    # Settle the filled orders at the execution price -
    for i in 1:fill_buys
        row, col, id = eligible_buyers[i];
        _settle_agent_order!(books, row, col, 1, price);
        if !isnothing(trace)
            trace.filled[id] = 1;
        end
    end
    for i in 1:fill_sells
        row, col, id = eligible_sellers[i];
        _settle_agent_order!(books, row, col, -1, price);
        if !isnothing(trace)
            trace.filled[id] = -1;
        end
    end

    # The dealer's reserves after the step: its cash times its shares is unchanged -
    dealer.inventory = inventory - net;
    dealer.cash = cash * inventory / dealer.inventory;
    return (executed_buys = fill_buys, executed_sells = fill_sells,
        suppressed_buys = length(buyers) - B, suppressed_sells = length(sellers) - S,
        market_maker_rejected_buys = B - fill_buys, market_maker_rejected_sells = S - fill_sells,
        execution_price = price, next_price = dealer.cash / dealer.inventory);
end
