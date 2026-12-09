# Types.jl — the types of the market model.
#
# Every trader holds one of three intentions: Buy = 0, Hold = 1, Sell = 2.

using Random # Xoshiro, the random number generator of the observers

# ---------------------------------------------------------------------------
# Abstract types
# ---------------------------------------------------------------------------
abstract type AbstractSimulationModel end
abstract type AbstractPriceModel end
abstract type AbstractEdgeAgentModel end
abstract type AbstractWorldModel end
abstract type AbstractPolicyModel end
abstract type AbstractAgentModel end

"""
    AbstractMarketObserver

An observer watches a simulation step by step. It can change the decisions of
the traders and record measurements. See the `market_...` functions in
`Simulate.jl` for the points at which the simulator calls an observer.
"""
abstract type AbstractMarketObserver end

# ---------------------------------------------------------------------------
# Rules, the grid, and traders
# ---------------------------------------------------------------------------

"""
    MyTwoDimensionalTotalisticWolframRuleModel <: AbstractPolicyModel

A totalistic rule on a two-dimensional grid. A trader looks at the intentions
of its four neighbors, and the rule gives the trader's next intention. Use
`build` to make one.

### Fields
- `index::Int64`: the rule number.
- `radius::Int64`: the number of neighbors, `4`.
- `number_of_colors::Int64`: the number of intentions, `3`.
- `neighborhoodstatesmap::Dict{Float64, Int64}`: from the mean intention of
  the neighbors, rounded to two digits, to the sum of their intentions.
- `rule::Dict{Int64, Int64}`: from the sum of the neighbors' intentions to the next intention.
- `weights::Vector{Float64}`: the weight of each neighbor in the mean, `1/radius`.
"""
mutable struct MyTwoDimensionalTotalisticWolframRuleModel <: AbstractPolicyModel

    # data -
    index::Int64;
    radius::Int64;
    number_of_colors::Int64;
    neighborhoodstatesmap::Dict{Float64, Int64};
    rule::Dict{Int64, Int64};
    weights::Vector{Float64};

    # constructor -
    MyTwoDimensionalTotalisticWolframRuleModel() = new();
end

"""
    MyTwoDimensionalFixedBoundaryGridWorld <: AbstractWorldModel

A rectangular grid whose first and last rows and columns are never updated.
Seats are numbered row by row. Use `build` to make one.

### Fields
- `states::Dict{Int64, Tuple{Int64,Int64}}`: from the number of a seat to its `(row, col)`.
- `coordinates::Dict{Tuple{Int64,Int64}, Int64}`: from `(row, col)` to the number of the seat.
- `width::Int64`: the number of columns.
- `height::Int64`: the number of rows.
"""
mutable struct MyTwoDimensionalFixedBoundaryGridWorld <: AbstractWorldModel

    # data -
    states::Dict{Int64, Tuple{Int64,Int64}};
    coordinates::Dict{Tuple{Int64,Int64}, Int64};
    width::Int64;
    height::Int64;

    # constructor -
    MyTwoDimensionalFixedBoundaryGridWorld() = new();
end

"""
    MySimpleTwoDimensionalAgentModel <: AbstractAgentModel

One trader on the grid. Use `build` to make one.

### Fields
- `index::Int64`: the number of the trader's seat.
- `rule::MyTwoDimensionalTotalisticWolframRuleModel`: the rule of the trader.
- `connections::Vector{Int64}`: the seat numbers of the left, right, upper, and
  lower neighbors. A neighbor outside the grid is `-1`.
"""
mutable struct MySimpleTwoDimensionalAgentModel <: AbstractAgentModel

    # data -
    index::Int64;
    rule::MyTwoDimensionalTotalisticWolframRuleModel;
    connections::Vector{Int64};

    # constructor -
    MySimpleTwoDimensionalAgentModel() = new();
end

# ---------------------------------------------------------------------------
# Edge traders and the price model of the first two simulators
# ---------------------------------------------------------------------------

"""
    MyBandEdgeAgentModel <: AbstractEdgeAgentModel

Edge traders that compare the share price with a band around its moving
average: Buy below the band, Sell above the band, Hold inside the band. Use
`build` to make one.

### Fields
- `α::Float64`: the learning rate of the moving average.
- `k::Float64`: the half-width of the band, in units of the moving absolute deviation.
- `coordinates::Set{Tuple{Int64,Int64}}`: the seats of the edge traders.
"""
mutable struct MyBandEdgeAgentModel <: AbstractEdgeAgentModel

    # data -
    α::Float64;
    k::Float64;
    coordinates::Set{Tuple{Int64,Int64}};

    # constructor -
    MyBandEdgeAgentModel() = new();
end

"""
    MyEndogenousPriceModel <: AbstractPriceModel

A price that moves with the net order imbalance `φ`, buys minus sells as a
fraction of the traders: the new price is the old price times `exp(λ * φ)`.
Use `build` to make one.

### Fields
- `λ::Float64`: the price impact.
- `P0::Float64`: the starting share price (USD/share).
"""
mutable struct MyEndogenousPriceModel <: AbstractPriceModel

    # data -
    λ::Float64;
    P0::Float64;

    # constructor -
    MyEndogenousPriceModel() = new();
end

"""
    MyModelASimulation <: AbstractSimulationModel

Model A: the edge traders read a price series from outside the model, and the
interior traders follow their rules. Use `build` to make one.

### Fields
- `number_of_rows::Int64`, `number_of_cols::Int64`: the size of the grid.
- `number_of_colors::Int64`: the number of intentions, `3`.
- `radius::Int64`: the number of neighbors, `4`.
- `rule_major_index::Int64`: the rule number of most traders.
- `rule_minor_index::Int64`: the rule number of the other traders.
- `minority_fraction::Float64`: the fraction of traders on the second rule.
- `edge_agent_model::MyBandEdgeAgentModel`: the edge traders.
"""
mutable struct MyModelASimulation <: AbstractSimulationModel

    # data -
    number_of_rows::Int64;
    number_of_cols::Int64;
    number_of_colors::Int64;
    radius::Int64;
    rule_major_index::Int64;
    rule_minor_index::Int64;
    minority_fraction::Float64;
    edge_agent_model::MyBandEdgeAgentModel;

    # constructor -
    MyModelASimulation() = new();
end

"""
    MyModelBSimulation <: AbstractSimulationModel

Settings of an early version of Model B, in which the orders of the traders
set the share price. `MyModelBConfiguration` replaced this type. Use `build`
to make one.

### Fields
- The fields of `MyModelASimulation`, and
- `price_model::MyEndogenousPriceModel`: the price model.
"""
mutable struct MyModelBSimulation <: AbstractSimulationModel

    # data -
    number_of_rows::Int64;
    number_of_cols::Int64;
    number_of_colors::Int64;
    radius::Int64;
    rule_major_index::Int64;
    rule_minor_index::Int64;
    minority_fraction::Float64;
    edge_agent_model::MyBandEdgeAgentModel;
    price_model::MyEndogenousPriceModel;

    # constructor -
    MyModelBSimulation() = new();
end

"""
    MySimulationResult

The output of a Model A run.

### Fields
- `frames::Dict{Int64, Array{Int64,2}}`: stored grids, by step index.
- `prices::Vector{Float64}`: the price series that the edge traders read (USD/share).
- `net_imbalance::Vector{Float64}`: the net order imbalance at each step.
- `edge_states::Vector{Int64}`: the intention of the edge traders at each step.
"""
struct MySimulationResult
    frames::Dict{Int64, Array{Int64,2}};
    prices::Vector{Float64};
    net_imbalance::Vector{Float64};
    edge_states::Vector{Int64};
end

# ---------------------------------------------------------------------------
# Model B: the orders of the traders set the share price
# ---------------------------------------------------------------------------

"""
    MyModelBConfiguration <: AbstractSimulationModel

All settings of one Model B run. Use `build` to make one. `build` fills in the
defaults and checks the values.

### Fields
- `number_of_rows::Int64`, `number_of_cols::Int64`: the size of the grid.
- `number_of_colors::Int64`: the number of intentions, `3`.
- `radius::Int64`: the number of neighbors, `4`.
- `steps::Int64`: the number of time steps.
- `seed::Int64`: the seed of all random draws of the run.
- `initial_condition::Symbol`: the starting grid, `:all_hold`, `:balanced_perturbation`, or `:custom`.
- `initial_buy_fraction::Float64`: the fraction of interior traders that start in Buy.
- `initial_sell_fraction::Float64`: the fraction of interior traders that start in Sell.
- `edge_fraction::Float64`: the fraction of edge seats that hold a technical trader.
- `α::Float64`: the learning rate of the moving average of the share price.
- `k::Float64`: the half-width of the band of the technical traders.
- `λ::Float64`: the price impact. Not used with reserve clearing.
- `P0::Float64`: the starting share price (USD/share).
- `minority_fraction::Float64`: the fraction of traders that get the second rule.
- `rule_major_index::Int64`: the rule number of most traders.
- `rule_minor_index::Int64`: the rule number of the other traders.
- `initial_cash::Float64`: the starting cash of each trader (USD).
- `initial_shares::Int64`: the starting shares of each trader.
- `cost_basis_rule::Bool`: if `true`, a trader sells only above its average cost.
- `edge_band_spread::Float64`: the spread of the band half-widths across technical traders. Zero gives every technical trader the half-width `k`.
- `market_maker_capacity::Float64`: the dealer depth `h`, the dealer's starting shares per trader. `Inf` is a dealer without limits.
"""
mutable struct MyModelBConfiguration <: AbstractSimulationModel

    # data -
    number_of_rows::Int64;
    number_of_cols::Int64;
    number_of_colors::Int64;
    radius::Int64;
    steps::Int64;
    seed::Int64;
    initial_condition::Symbol;
    initial_buy_fraction::Float64;
    initial_sell_fraction::Float64;
    edge_fraction::Float64;
    α::Float64;
    k::Float64;
    λ::Float64;
    P0::Float64;
    minority_fraction::Float64;
    rule_major_index::Int64;
    rule_minor_index::Int64;
    initial_cash::Float64;
    initial_shares::Int64;
    cost_basis_rule::Bool;
    edge_band_spread::Float64;
    market_maker_capacity::Float64;

    # constructor -
    MyModelBConfiguration() = new();
end

"""
    MyAgentBooks

The cash and shares of every trader. Each field is a matrix with the shape of
the grid. Use `build_agent_books` to make one.

### Fields
- `cash::Matrix{Float64}`: the cash of each trader (USD).
- `shares::Matrix{Int64}`: the shares of each trader.
- `avg_cost::Matrix{Float64}`: the average price that each trader paid for its
  shares (USD/share). A buy updates it, and a sell leaves it unchanged.
"""
struct MyAgentBooks
    cash::Matrix{Float64};
    shares::Matrix{Int64};
    avg_cost::Matrix{Float64};
end

"""
    MyOrderTrace

An optional record of the orders of one step. Each field is a matrix with the
shape of the grid, with `+1` for a buy, `-1` for a sell, and `0` for no order.
Use `MyOrderTrace(nrows, ncols)` to make an empty one.

### Fields
- `desired::Matrix{Int8}`: the order that each trader wants to place.
- `eligible::Matrix{Int8}`: the orders that the traders can afford.
- `filled::Matrix{Int8}`: the orders that were filled.
"""
struct MyOrderTrace
    desired::Matrix{Int8};
    eligible::Matrix{Int8};
    filled::Matrix{Int8};
end

"""
    MyMarketMaker

The dealer, which takes the other side of the traders' orders. Use
`build_reserve_dealer` or `build_market_maker` to make one.

### Fields
- `cash::Float64`: the dealer's cash (USD).
- `inventory::Int64`: the dealer's shares.
- `initial_cash::Float64`: the dealer's starting cash (USD).
- `initial_inventory::Int64`: the dealer's starting shares.
- `min_inventory::Int64`: the fewest shares that the dealer may hold.
- `max_inventory::Int64`: the most shares that the dealer may hold.
- `credit_limit::Float64`: the cash that the dealer may borrow (USD).
- `unlimited::Bool`: if `true`, the dealer fills every order that a trader can
  afford, and its cash and shares may become negative.
"""
mutable struct MyMarketMaker
    cash::Float64;
    inventory::Int64;
    initial_cash::Float64;
    initial_inventory::Int64;
    min_inventory::Int64;
    max_inventory::Int64;
    credit_limit::Float64;
    unlimited::Bool;
end

"""
    MyModelBSimulationResult

The output of a Model B run: a few stored grids and the full history of the
market. Series that describe the state of the market have `steps + 1` entries,
and entry `1` is the start of the run. Series that describe what happened in a
step have `steps` entries.

### Fields
- `frames::Dict{Int64, Array{Int64,2}}`: stored grids, by step index. Steps `0` and `steps` are always stored.
- `prices::Vector{Float64}`: the share price (USD/share). Length `steps + 1`.
- `log_returns::Vector{Float64}`: the log return of each step. Length `steps`.
- `net_imbalance::Vector{Float64}`: filled buys minus filled sells, as a fraction of the traders. Length `steps`.
- `buy_fraction`, `hold_fraction`, `sell_fraction::Vector{Float64}`: the fractions of interior traders in each intention. Length `steps + 1`.
- `edge_buy_count`, `edge_hold_count`, `edge_sell_count::Vector{Int64}`: the numbers of technical traders along the edge in each intention. Length `steps`.
- `edge_switches::Int64`: the number of intention changes of the technical traders along the edge.
- `ema_price::Vector{Float64}`: the moving average of the share price. Length `steps + 1`.
- `ema_volatility::Vector{Float64}`: the moving absolute deviation of the share price. Length `steps + 1`.
- `band_lower`, `band_upper::Vector{Float64}`: the band for the half-width `k`. Length `steps + 1`.
- `executed_buys`, `executed_sells::Vector{Int64}`: the filled orders. Length `steps`.
- `suppressed_buys`, `suppressed_sells::Vector{Int64}`: the orders that the traders could not afford. Length `steps`.
- `market_maker_rejected_buys`, `market_maker_rejected_sells::Vector{Int64}`: the orders that the traders could afford and the dealer did not fill. Length `steps`.
- `total_cash::Vector{Float64}`: the cash of all traders (USD). Length `steps + 1`.
- `total_shares::Vector{Int64}`: the shares of all traders. Length `steps + 1`.
- `market_maker_cash::Vector{Float64}`: the dealer's cash (USD). Length `steps + 1`.
- `market_maker_inventory::Vector{Int64}`: the dealer's shares. Length `steps + 1`.
- `final_books::MyAgentBooks`: the cash and shares of every trader after the last step.
- `final_market_maker::MyMarketMaker`: the dealer after the last step.
- `edge_coordinates::Vector{Tuple{Int64,Int64}}`: the seats of the technical traders along the edge.
- `edge_k::Vector{Float64}`: the band half-width of each technical trader along the edge, in the order of `edge_coordinates`.
- `config::MyModelBConfiguration`: the settings of the run.
"""
struct MyModelBSimulationResult
    frames::Dict{Int64, Array{Int64,2}};
    prices::Vector{Float64};
    log_returns::Vector{Float64};
    net_imbalance::Vector{Float64};
    buy_fraction::Vector{Float64};
    hold_fraction::Vector{Float64};
    sell_fraction::Vector{Float64};
    edge_buy_count::Vector{Int64};
    edge_hold_count::Vector{Int64};
    edge_sell_count::Vector{Int64};
    edge_switches::Int64;
    ema_price::Vector{Float64};
    ema_volatility::Vector{Float64};
    band_lower::Vector{Float64};
    band_upper::Vector{Float64};
    executed_buys::Vector{Int64};
    executed_sells::Vector{Int64};
    suppressed_buys::Vector{Int64};
    suppressed_sells::Vector{Int64};
    market_maker_rejected_buys::Vector{Int64};
    market_maker_rejected_sells::Vector{Int64};
    total_cash::Vector{Float64};
    total_shares::Vector{Int64};
    market_maker_cash::Vector{Float64};
    market_maker_inventory::Vector{Int64};
    final_books::MyAgentBooks;
    final_market_maker::MyMarketMaker;
    edge_coordinates::Vector{Tuple{Int64,Int64}};
    edge_k::Vector{Float64};
    config::MyModelBConfiguration;
end

# ---------------------------------------------------------------------------
# Following: shared advice and copying another trader's orders
# ---------------------------------------------------------------------------

"""
    FollowingProtocol

The settings of a following study. Make one with keywords, for example
`FollowingProtocol(mode = :advice, adoption = 0.2)`.

### Fields
- `mode::Symbol`: what the followers follow. `:none`, `:advice`,
  `:copy_filled`, `:copy_desired`, `:replay_filled`, or `:replay_desired`.
- `adoption::Float64`: the fraction of interior traders that are followers.
- `sources::Int64`: the number of advice sources or of leaders that are followed.
- `independent::Bool`: if `true`, each follower has its own advice source.
- `replicate::Int64`: the number of the replicate, which sets the random draws of the study.
- `pre::Int64`: the number of steps before following starts.
- `stop_after::Int64`: the number of steps that following lasts.
- `persistence::Float64`: the probability that an advice source keeps its advice for another step.
- `lag::Int64`: the number of steps between a leader's order and the follower's copy.
- `staggered::Bool`: if `true`, the followers use lags from `1` to `lag`.
- `reverse_advice::Bool`: if `true`, the followers do the opposite of the advice.
- `leader_selection::Symbol`: `:random`, or `:winners` for the leaders with the highest returns before following starts.
- `pool_size::Int64`: the number of traders set aside as possible leaders.
"""
struct FollowingProtocol
    mode::Symbol;
    adoption::Float64;
    sources::Int64;
    independent::Bool;
    replicate::Int64;
    pre::Int64;
    stop_after::Int64;
    persistence::Float64;
    lag::Int64;
    staggered::Bool;
    reverse_advice::Bool;
    leader_selection::Symbol;
    pool_size::Int64;
end

"""
    FollowingPopulation

Who leads and who follows in a following study. Seats are linear indices of
the grid. Use `following_population` to make one.

### Fields
- `interior::Vector{Int64}`: the seats of all interior traders.
- `leaders::Vector{Int64}`: the seats set aside as possible leaders.
- `followers::Vector{Int64}`: the seats of the followers.
- `others::Vector{Int64}`: the interior seats that are neither leaders nor followers.
- `source_of::Vector{Int64}`: the source that each follower follows.
- `weights::Vector{Float64}`: the fraction of followers on each source.
"""
struct FollowingPopulation
    interior::Vector{Int64};
    leaders::Vector{Int64};
    followers::Vector{Int64};
    others::Vector{Int64};
    source_of::Vector{Int64};
    weights::Vector{Float64};
end

"""
    FollowingObserver <: AbstractMarketObserver

The observer of a following study. It sets the intentions of the followers
before each step and records the orders and the wealth of the traders. Use
`FollowingObserver(config, protocol)` to make one, and use a new observer for
each run.

### Fields
- `protocol::FollowingProtocol`: the settings of the study.
- `population::FollowingPopulation`: who leads and who follows.
- `trace::MyOrderTrace`: the orders of the current step.
- `config::MyModelBConfiguration`: the settings of the run.
- `trader_ids::Vector{Int64}`: the seats of all traders.
- `follower_mask::BitVector`: `true` at the seats of the followers.
- `source_rngs::Vector{Xoshiro}`: the random number generator of each advice source.
- `source_states::Vector{Int8}`: the current advice of each source (`+1` buy, `0` hold, `-1` sell).
- `selected_leaders::Vector{Int64}`: the leaders that are followed, as positions in `population.leaders`.
- `delays::Vector{Int64}`: the lag of each follower.
- `desired_history`, `filled_history::Matrix{Int8}`: the last `lag` desired and filled orders of each leader.
- `replay::Union{Nothing,Matrix{Int8}}`: recorded leader orders to replay, or `nothing`.
- `masked_states::Union{Nothing,Matrix{UInt8}}`: recorded follower intentions that the other traders see, or `nothing`.
- `desired_tape`, `filled_tape::Union{Nothing,Matrix{Int8}}`: the recorded orders of the leaders at every step, or `nothing`.
- `state_tape::Union{Nothing,Matrix{UInt8}}`: the recorded grid at every step, or `nothing`.
- `start_value::Vector{Float64}`: the wealth of each trader when following starts.
- `rank_value::Vector{Float64}`: the wealth of each trader 500 steps before following starts.
- `peak_value::Vector{Float64}`: the highest wealth of each trader since following started.
- `max_drawdown::Vector{Float64}`: the largest fall of each trader's wealth from its peak.
- `final_value::Vector{Float64}`: the wealth of each trader at the last recorded step.
- `order_counts::Matrix{Int64}`: per trader, the numbers of desired buys and sells, affordable buys and sells, and filled buys and sells since following started.
- `buy_steps`, `sell_steps::Vector{Int64}`: the number of steps each trader wanted to buy or to sell.
- `trajectory::Matrix{Float64}`: one row per step with the columns in `FOLLOWING_TRAJECTORY_COLUMNS`.
- `start_fingerprint::String`: a hash of the market when following starts.
- `last_step::Int64`: the last step that the observer saw.
- `initialized::Bool`: `true` once a run has started with this observer.
"""
mutable struct FollowingObserver <: AbstractMarketObserver
    protocol::FollowingProtocol;
    population::FollowingPopulation;
    trace::MyOrderTrace;
    config::MyModelBConfiguration;
    trader_ids::Vector{Int64};
    follower_mask::BitVector;
    source_rngs::Vector{Xoshiro};
    source_states::Vector{Int8};
    selected_leaders::Vector{Int64};
    delays::Vector{Int64};
    desired_history::Matrix{Int8};
    filled_history::Matrix{Int8};
    replay::Union{Nothing,Matrix{Int8}};
    masked_states::Union{Nothing,Matrix{UInt8}};
    desired_tape::Union{Nothing,Matrix{Int8}};
    filled_tape::Union{Nothing,Matrix{Int8}};
    state_tape::Union{Nothing,Matrix{UInt8}};
    start_value::Vector{Float64};
    rank_value::Vector{Float64};
    peak_value::Vector{Float64};
    max_drawdown::Vector{Float64};
    final_value::Vector{Float64};
    order_counts::Matrix{Int64};
    buy_steps::Vector{Int64};
    sell_steps::Vector{Int64};
    trajectory::Matrix{Float64};
    start_fingerprint::String;
    last_step::Int64;
    initialized::Bool;
end

# ---------------------------------------------------------------------------
# Open market types
# ---------------------------------------------------------------------------

"""
    MyEntryMix

The rule that a new player brings into an open market. Use `build` to make one.

### Fields
- `kind::Symbol`: how the rule of a new player is chosen.
    - `:seat`: the new player takes the rule of its seat.
    - `:uniform`: any of the 19,683 rules, each equally likely.
    - `:spread`: the base rule, with each of its nine responses changed with probability `change`.
    - `:rules`: one of the rules in `tables`.
- `base::Vector{Int64}`: lookup table of the base rule. Used by `:spread` only.
- `change::Float64`: probability that one response of the base rule changes. Used by `:spread` only.
- `tables::Vector{Vector{Int64}}`: lookup tables of the rules to choose from. Used by `:rules` only.
- `cumulative::Vector{Float64}`: cumulative probabilities of the rules in `tables`. Used by `:rules` only.

A lookup table has nine entries. Entry `c + 1` is the next intention of a
trader whose four neighbors sum to `c`, with Buy = 0, Hold = 1, and Sell = 2.
"""
mutable struct MyEntryMix

    # How the rule is chosen -
    kind::Symbol;

    # Settings of the :spread kind -
    base::Vector{Int64};
    change::Float64;

    # Settings of the :rules kind -
    tables::Vector{Vector{Int64}};
    cumulative::Vector{Float64};

    # Empty constructor; build fills every field -
    MyEntryMix() = new();
end

"""
    MyOpenMarketObserver <: AbstractMarketObserver

The open market, attached to the simulator as an observer. The simulator calls
the observer before each step, when orders execute, after orders execute, and
when intentions update. Use `build` to make one. With every setting at its
default, a run equals the run with no observer.

### Fields: dealer noise
- `noise_rng::Xoshiro`: random numbers for the dealer noise.
- `step_volatility::Float64`: standard deviation of the log noise in one regular step.

### Fields: turnover and contrarian players
- `turnover_rng::Xoshiro`: random numbers for who leaves and for contrarian draws.
- `refresh_rate::Float64`: probability that an interior trader leaves at the start of a regular step.
- `open_step::Int64`: first step with turnover.
- `contrarian_fraction::Float64`: fraction of contrarian players, at `open_step` and among new players.
- `contrarian_table::Vector{Int64}`: lookup table of the contrarian rule.
- `starting_contrarians::Matrix{Bool}`: seats that hold a contrarian at `open_step`.
- `is_contrarian::Matrix{Bool}`: seats that hold a contrarian now.

### Fields: fresh players
- `is_fresh::Matrix{Bool}`: seats that receive a fresh player.
- `fresh_step::Int64`: fresh players arrive before step `fresh_step + 1`.
- `fresh_table::Vector{Int64}`: lookup table of the rule of the fresh players.

### Fields: technical traders inside the grid
- `is_technical::Matrix{Bool}`: seats that hold a technical trader. These seats
  never take a contrarian, fresh, or entry-mix rule.

### Fields: resources of a new player
- `cash::Float64`: cash of a new player (USD).
- `shares::Int64`: shares of a new player.

### Fields: entry mix
- `entry::MyEntryMix`: the rule that a new player brings.
- `entry_rng::Xoshiro`: random numbers for the rules of new players.
- `entry_step::Int64`: first step at which new players draw from `entry`.
- `start_from_mix::Bool`: if `true`, the starting traders draw from `entry` at `open_step`.
- `start_rng::Xoshiro`: random numbers for the rules of the starting traders.
- `has_own_rule::Matrix{Bool}`: seats whose trader brought its own rule.
- `own_table::Array{Int64,3}`: `own_table[r, c, :]` is the lookup table of the trader in seat `(r, c)`.
- `tracked_table::Vector{Int64}`: lookup table of one rule to count, or empty.

### Fields: trading hours
- `regular_steps::Int64`: steps of regular hours in one day.
- `closed_steps::Int64`: steps with the exchange closed in one day. Zero means the exchange never closes.
- `closed_activity::Float64`: while closed, the probability that an order reaches
  the dealer, and the multiplier of the arrival rate of new players.
- `closed_attention::Float64`: while closed, the probability that a trader updates its intention at an update step.
- `closed_noise::Float64`: while closed, the multiplier of the variance of the dealer noise.
- `closed_update_every::Int64`: while closed, traders update on every `closed_update_every`-th step.
- `session_rng::Xoshiro`: random numbers for which orders reach the dealer.
- `attention_rng::Xoshiro`: random numbers for which traders update.
- `looks::Matrix{Float64}`: one uniform draw per seat, for attention.
- `allowed::Matrix{Float64}`: one uniform draw per seat, for orders.
- `scratch::Matrix{Int64}`: the grid of intentions with the held-back orders set to Hold.

### Fields: records
- `history::Matrix{Float64}`: one row per step. The columns are:
    1. players replaced,
    2. cash added to traders (USD),
    3. shares added to traders,
    4. log noise applied to the dealer's cash,
    5. cash added to the dealer by the noise (USD),
    6. fraction of interior traders with no shares, before the step,
    7. fraction of interior traders with less cash than the share price, before the step,
    8. number of contrarian players,
    9. number of traders who brought their own rule,
    10. number of traders who brought the tracked rule,
    11. `1` in regular hours and `0` while the exchange is closed,
    12. orders held back from the dealer,
    13. interior traders who kept their intention because they did not update.
- `minimum_cash::Float64`: smallest cash balance of any trader after any step (USD).
- `minimum_shares::Int64`: smallest share balance of any trader after any step.
"""
mutable struct MyOpenMarketObserver <: AbstractMarketObserver

    # Dealer noise -
    noise_rng::Xoshiro;
    step_volatility::Float64;

    # Turnover and contrarian players -
    turnover_rng::Xoshiro;
    refresh_rate::Float64;
    open_step::Int64;
    contrarian_fraction::Float64;
    contrarian_table::Vector{Int64};
    starting_contrarians::Matrix{Bool};
    is_contrarian::Matrix{Bool};

    # Fresh players -
    is_fresh::Matrix{Bool};
    fresh_step::Int64;
    fresh_table::Vector{Int64};

    # Technical traders inside the grid -
    is_technical::Matrix{Bool};

    # Resources of a new player -
    cash::Float64;
    shares::Int64;

    # Entry mix -
    entry::MyEntryMix;
    entry_rng::Xoshiro;
    entry_step::Int64;
    start_from_mix::Bool;
    start_rng::Xoshiro;
    has_own_rule::Matrix{Bool};
    own_table::Array{Int64,3};
    tracked_table::Vector{Int64};

    # Trading hours -
    regular_steps::Int64;
    closed_steps::Int64;
    closed_activity::Float64;
    closed_attention::Float64;
    closed_noise::Float64;
    closed_update_every::Int64;
    session_rng::Xoshiro;
    attention_rng::Xoshiro;
    looks::Matrix{Float64};
    allowed::Matrix{Float64};
    scratch::Matrix{Int64};

    # Records -
    history::Matrix{Float64};
    minimum_cash::Float64;
    minimum_shares::Int64;

    # Empty constructor; build fills every field -
    MyOpenMarketObserver() = new();
end
