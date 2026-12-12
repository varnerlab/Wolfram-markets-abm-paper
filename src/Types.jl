# ------------------------------------------------------------------------------------------------ #
# Types.jl
#
# The types of the trader policy, the entry mix, the social graph, and the market. Each model type
# except MyOrderModel is a mutable struct with an empty constructor; the `build(...)` methods in
# Factory.jl fill the fields in and check the settings. An order is created directly, with
# MyOrderModel(trader, side, step, limit).
#
# Public types:
#
#   MyTraderPolicyModel     the policy of a trader: one base rule for each middle color
#   MyEntryMixModel         the distribution from which a new trader draws its base rules
#   AbstractSocialGraphKind the family of graph kinds, with the tags GridSocialGraph, RandomSocialGraph,
#                           PreferentialSocialGraph, and SmallWorldSocialGraph
#   MySocialGraphModel      the social graph: whom each trader follows, and how much attention it pays
#   MyOrderModel            one order in the buy queue or the sell queue, with its limit price
#   MyDealerModel           the constant-product dealer that fills orders and sets the price
#   AbstractExitRule        the family of exit rules, with the tags NoExit, ExitWhenEmpty, and
#                           RandomTurnover
#   AbstractBinRounding     the family of bin roundings, with the tags RoundHalfTowardZero,
#                           RoundHalfDown, and RoundHalfAwayFromZero
#   AbstractReading         the family of readings, with the tags ReadIntentions and ReadColors
#   AbstractFillRule        the family of fill rules, with the tag FillAtAnyPrice and the rules
#                           LimitPriceFill and ChanceFill
#   MySocialMarketModel     the market: the graph, the dealer, the two queues, and the state of
#                           the player in each seat
# ------------------------------------------------------------------------------------------------ #

"""
    mutable struct MyTraderPolicyModel

The policy of a trader in the social-graph market. Each trader has a color from `-K`, the Sell end, to
`K`, the Buy end, with `K = div(colors - 1, 2)`. In each step, the trader reads a bin from `-B` to `B` from
the traders it follows, with `B = div(bins - 1, 2)`, and the policy gives a signal from the trader's own
middle color and that bin. A signal is a whole number from `-D` to `D`, where `D` is the largest step, the
setting `maxstep`: a positive signal is a Buy signal, a negative signal is a Sell signal, and the signal
`0` is the Hold signal. The policy stores one base rule for each middle color `-K + 1` to `K - 1`: the
digit of the rule number in base `2D + 1` at the power `b + B`, minus `D`, is the signal for bin `b`. The
ladder then adds the signal to the color, so the trader moves by the size of the signal, except that a step
that would pass an end of the ladder stops at that end. A trader at either end returns to the middle color
`0`, except in a market with the fill rule `LimitPriceFill(tolerance)` or `ChanceFill(chance)`, where a
trader whose order waits in a queue stays at its end unless a forced panic moves it to the Sell end
(`AbstractFillRule`).
Call an instance `policy` like a function, `policy(s, b)`, to get the signal for own color `s` and bin `b`.

### Fields
- `colors::Int64`: the number of colors, an odd number at least `3`.
- `bins::Int64`: the number of bins, an odd number at least `3`, with `(2 ⋅ maxstep + 1)^bins` at most
  `2^63 - 1`: at most `39` bins for `maxstep = 1` and `27` bins for `maxstep = 2`.
- `maxstep::Int64`: the largest step `D`, a whole number from `1` to `colors - 2`, which is `2K - 1`.
- `rules::Dict{Int64, Int64}`: middle color `s` => the rule number of the base rule that gives its
  signals, from `0` to `(2 ⋅ maxstep + 1)^bins - 1`.
- `table::Matrix{Int64}`: the next color from the policy and the ladder, of size `colors × bins`. Row
  `s + K + 1` holds own color `s`, and column `b + B + 1` holds bin `b`. The table is filled when the
  policy is built, so build a new policy to change a base rule.

### How to create one
Call `build(MyTraderPolicyModel, (colors = 5, bins = 9, maxstep = 1, rules = Dict(-1 => 6426, 0 => 6426, 1 => 6426)))`,
defined in Factory.jl.
"""
mutable struct MyTraderPolicyModel

    # data -
    colors::Int64 # the number of colors
    bins::Int64 # the number of bins
    maxstep::Int64 # the largest step D: a signal is a whole number from -D to D
    rules::Dict{Int64, Int64} # middle color => the rule number of its base rule
    table::Matrix{Int64} # the next color from the policy and the ladder: own color (row) and bin (column)

    # empty constructor: new() makes a policy with no fields set; build(...) in Factory.jl fills them in -
    MyTraderPolicyModel() = new()
end

"""
    mutable struct MyEntryMixModel

The distribution from which a new trader draws its base rules. A signal of a base rule is a whole number
`a` from `-D` to `D`, where `D` is the largest step, the setting `maxstep`. For middle color `s` and bin
`b`, with the bins running from `-B` to `B` and `B = div(bins - 1, 2)`, the chance of signal `a` is
proportional to `exp(h_s ⋅ (a / D) + J_s ⋅ (b / B) ⋅ (a / D) - μ_s ⋅ (|a| / D))`, where `h_s` is the lean
(a positive value favors Buy), `J_s` is the conformity (a positive value favors the signals that have the
sign of the bin), and `μ_s` is the Hold preference of middle color `s`. The lean `h_s` and the conformity
`J_s` multiply the factor `a / D`, which runs from `-1` to `1`, and the Hold preference `μ_s` multiplies the
factor `|a| / D`, which runs from `0` to `1`, so the three settings act with the same strength on the
largest signals `-D` and `D` for every largest step `D`.

### Fields
- `colors::Int64`: the number of colors, an odd number at least `3`.
- `bins::Int64`: the number of bins, an odd number at least `3`, with `(2 ⋅ maxstep + 1)^bins` at most
  `2^63 - 1`: at most `39` bins for `maxstep = 1` and `27` bins for `maxstep = 2`.
- `maxstep::Int64`: the largest step `D`, a whole number from `1` to `colors - 2`, which is `2K - 1` with
  `K = div(colors - 1, 2)`.
- `lean::Dict{Int64, Float64}`: middle color `s` => the lean `h_s`.
- `conformity::Dict{Int64, Float64}`: middle color `s` => the conformity `J_s`.
- `hold::Dict{Int64, Float64}`: middle color `s` => the Hold preference `μ_s`.
- `pricesensitive::Float64`: the chance, from `0` to `1`, that a new trader is price-sensitive.
- `chances::Array{Float64, 3}`: the chance of each signal, of size `(colors - 2) × bins × (2 ⋅ maxstep + 1)`.
  Index `s + K` holds middle color `s`, index `b + B + 1` holds bin `b`, and index `a + maxstep + 1` holds
  signal `a`. The table is filled when the entry mix is built, so a change to `lean`, `conformity`, or
  `hold` afterward changes no chance; build a new entry mix to change a setting.

### How to create one
Call `build(MyEntryMixModel, (colors = 5, bins = 9, maxstep = 1, lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0))`,
defined in Factory.jl.
"""
mutable struct MyEntryMixModel

    # data -
    colors::Int64 # the number of colors
    bins::Int64 # the number of bins
    maxstep::Int64 # the largest step D: a signal is a whole number from -D to D
    lean::Dict{Int64, Float64} # middle color => the lean h_s
    conformity::Dict{Int64, Float64} # middle color => the conformity J_s
    hold::Dict{Int64, Float64} # middle color => the Hold preference μ_s
    pricesensitive::Float64 # the chance that a new trader is price-sensitive
    chances::Array{Float64, 3} # the chance of each signal: middle color, bin, signal

    # empty constructor: new() makes a mix with no fields set; build(...) in Factory.jl fills them in -
    MyEntryMixModel() = new()
end

"""
    abstract type AbstractSocialGraphKind end

The family of social-graph kinds. A kind says how the traders choose whom to follow. The members are
[`GridSocialGraph`](@ref), [`RandomSocialGraph`](@ref), [`PreferentialSocialGraph`](@ref), and
[`SmallWorldSocialGraph`](@ref). We pass a member as the `kind` setting of
`build(MySocialGraphModel, ...)` to choose the graph it builds.
"""
abstract type AbstractSocialGraphKind end

# Graph-kind tag types. A tag type has no fields. We create one with empty parentheses, e.g.,
# GridSocialGraph(), and pass it to build(...) to choose how the traders choose whom to follow -

"""
    struct GridSocialGraph <: AbstractSocialGraphKind

A tag for a square grid that wraps around at its edges. Each trader follows its 4 nearest neighbors
(up, down, left, and right).
"""
struct GridSocialGraph <: AbstractSocialGraphKind end

"""
    struct RandomSocialGraph <: AbstractSocialGraphKind

A tag for a random graph. Each trader follows a random number of traders, chosen at random from all the
others.
"""
struct RandomSocialGraph <: AbstractSocialGraphKind end

"""
    struct PreferentialSocialGraph <: AbstractSocialGraphKind

A tag for a preferential-attachment graph. Traders join one at a time, and each new trader is more likely
to follow a trader who already has many followers, so a few traders become hubs.
"""
struct PreferentialSocialGraph <: AbstractSocialGraphKind end

"""
    struct SmallWorldSocialGraph <: AbstractSocialGraphKind

A tag for a small-world graph. The traders sit on a ring and follow their nearest traders; a few of those
links are moved to random traders, which gives shortcuts across the ring.
"""
struct SmallWorldSocialGraph <: AbstractSocialGraphKind end

"""
    mutable struct MySocialGraphModel

The social graph of the market: whom each trader follows, and how much attention it pays to each trader
it follows. The graph is directed: a trader with many followers appears in the lists of many other
traders.

### Fields
- `kind::AbstractSocialGraphKind`: the kind of graph, e.g., `PreferentialSocialGraph()`.
- `followed::Vector{Vector{Int64}}`: entry `i` lists the traders that trader `i` follows.
- `attention::Vector{Vector{Float64}}`: entry `i` holds the attention weights of trader `i`, one for each
  trader in `followed[i]`, in the same order.

### How to create one
Call `build(MySocialGraphModel, (kind = PreferentialSocialGraph(), number_of_traders = 65536, mean_followed = 4, attention = (0.5, 1.0), rewire = 0.1, seed = 1))`,
defined in Factory.jl.
"""
mutable struct MySocialGraphModel

    # data -
    kind::AbstractSocialGraphKind # how the traders chose whom to follow
    followed::Vector{Vector{Int64}} # trader i => the traders it follows
    attention::Vector{Vector{Float64}} # trader i => the attention weight of each trader it follows

    # empty constructor: new() makes a graph with no fields set; build(...) in Factory.jl fills them in -
    MySocialGraphModel() = new()
end

"""
    struct MyOrderModel

One order in the buy queue or the sell queue of the market. An order asks to buy or to sell one share, and
carries a limit price. Under the fill rule `LimitPriceFill(tolerance)`, a Buy order trades only at a price at
or below its limit price, and a Sell order trades only at a price at or above its limit price. Under the fill
rules `FillAtAnyPrice()` and `ChanceFill(chance)`, the limit price is `Inf` for a Buy order and `-Inf` for a
Sell order, and the fill rule does not read it.

### Fields
- `trader::Int64`: the number of the trader who placed the order, from `1` to the number of traders.
- `side::Int64`: Buy (`1`) or Sell (`-1`).
- `step::Int64`: the step at which the trader placed the order.
- `limit::Float64`: the limit price of the order. Under `LimitPriceFill(tolerance)`, the limit price is
  `P ⋅ (1 + tolerance)` for a Buy order and `P ⋅ (1 - tolerance)` for a Sell order, where `P` is the dealer's
  price when the trader placed the order. Under the other two fill rules, the limit price is `Inf` for a Buy
  order and `-Inf` for a Sell order.

### How to create one
Call `MyOrderModel(trader, side, step, limit)`, e.g., `MyOrderModel(7, 1, 12, 100.2)` for a Buy order that
trader `7` placed at step `12` with the limit price `100.2`, or `MyOrderModel(7, -1, 12, -Inf)` for a Sell
order that can trade at any price.
"""
struct MyOrderModel
    trader::Int64 # the trader who placed the order
    side::Int64 # 1 Buy, -1 Sell
    step::Int64 # the step at which the order was placed
    limit::Float64 # the limit price: Inf for a Buy order and -Inf for a Sell order that can trade at any price
end

"""
    mutable struct MyDealerModel

The constant-product dealer of the market. The dealer keeps the product of its cash `W` and its shares `Q`
fixed, and the price of the dealer is its cash divided by its shares, `W / Q`, the value that
`dealerprice(...)` returns. In each step, the orders in the buy queue and the sell queue that can trade
under the fill rule of the market trade with each other at the dealer's price, in their order of arrival.
The dealer then fills the orders that are left over and can trade under the fill rule, at its price for one
share, `W / (Q - 1)` for a Buy order and `W / (Q + 1)` for a Sell order. Under `FillAtAnyPrice()`, every
order can trade, so the orders at the fronts of the two queues trade with each other, and the dealer fills
the orders that are left over. Under `LimitPriceFill(tolerance)`, an order can trade only at a price inside
its limit price. Under `ChanceFill(chance)`, the draw of an order in the step decides whether the order can
trade, whatever the price.

### Fields
- `cash::Float64`: the dealer's cash `W`.
- `shares::Float64`: the dealer's shares `Q`.
- `limit::Int64`: the most orders the dealer fills in one step.
- `number_of_traders::Int64`: the number of traders that the dealer was built for. The market builder
  `build(MySocialMarketModel, ...)` checks that this number equals the number of seats of the market.

### How to create one
Call `build(MyDealerModel, (price = 100.0, depth = 5.0, number_of_traders = 65536, limit_per_trader = 10 / 225))`,
defined in Factory.jl.
"""
mutable struct MyDealerModel

    # data -
    cash::Float64 # the dealer's cash W
    shares::Float64 # the dealer's shares Q
    limit::Int64 # the most orders filled in one step
    number_of_traders::Int64 # the number of traders the dealer was built for

    # empty constructor: new() makes a dealer with no fields set; build(...) in Factory.jl fills them in -
    MyDealerModel() = new()
end

"""
    abstract type AbstractExitRule end

The family of exit rules. The market has one seat for each trader of the social graph, and the player in
a seat is the trader who trades from it. An exit rule says when a player leaves the market; a new player
then takes the seat. The members are [`NoExit`](@ref), [`ExitWhenEmpty`](@ref), and
[`RandomTurnover`](@ref). We pass a member as the `exitrule` setting of `build(MySocialMarketModel, ...)`.
"""
abstract type AbstractExitRule end

# Exit-rule types. NoExit and ExitWhenEmpty are tag types with no fields; RandomTurnover holds its
# chance. We create one with parentheses, e.g., NoExit() or RandomTurnover(0.001) -

"""
    struct NoExit <: AbstractExitRule

A tag for a closed market: no player leaves, and no new player enters. The check at the end of each step
draws no random numbers. The total cash and the total shares of the players and the dealer stay fixed.
"""
struct NoExit <: AbstractExitRule end

"""
    struct ExitWhenEmpty <: AbstractExitRule

A tag for an open market in which a player leaves when it owns no share, or when its cash is below the
dealer's price. The check runs at the end of each step `t`, after the dealer's fills, and uses the
dealer's price after those fills. Only a player who entered before step `t` can leave at step `t`, and the
rule covers social and price-sensitive players alike. A player who leaves takes its cash and its shares
out of the market, and its orders in the two queues are canceled. A new player takes the seat of each
player who leaves, at the end of the same step and after the check, so every new player takes part in at
least one full step before it can leave. The check draws no random numbers.
"""
struct ExitWhenEmpty <: AbstractExitRule end

"""
    struct RandomTurnover <: AbstractExitRule

An exit rule for random turnover: at the end of each step, after the dealer's fills, the player in each
seat leaves with the chance `chance`, whatever its cash and its shares, and a new player takes the seat.
The check takes one uniform draw from the turnover stream `turnoverrng` of the market for each seat, in
seat order, in every step, whatever player the seat holds. No other part of the market draws from the
turnover stream, so two runs on the same social graph with the same seed and the same chance see the same
seats leave at the same steps. A player who leaves takes its cash and its shares out of the market, and
its orders in the two queues are canceled.

### Fields
- `chance::Float64`: the chance, from `0` to `1`, that the player in a seat leaves in one step. The
  market builder `build(MySocialMarketModel, ...)` checks the range.

### How to create one
Call `RandomTurnover(0.001)`.
"""
struct RandomTurnover <: AbstractExitRule
    chance::Float64 # the chance that the player in a seat leaves in one step
end

"""
    abstract type AbstractBinRounding end

The family of bin roundings. The bin of a social trader, a trader who reads the traders it follows, is
the value `B ⋅ total / largest` rounded to a whole number from `-B` to `B`, with `B = div(bins - 1, 2)`.
Here `total` is the sum of the values that the trader sees from the last step, and `largest` is the largest
possible sum: `S ⋅ m` for a trader that follows `m` traders, where `S` is the largest value that one followed
trader can show. A bin rounding says which way a value exactly halfway between two whole numbers goes. The
members are [`RoundHalfTowardZero`](@ref), [`RoundHalfDown`](@ref), and [`RoundHalfAwayFromZero`](@ref). A
half occurs exactly when `2 ⋅ B ⋅ total / largest` is an odd whole number. We pass a member as the
`rounding` setting of `build(MySocialMarketModel, ...)`.
"""
abstract type AbstractBinRounding end

# Bin-rounding tag types. A tag type has no fields. We create one with empty parentheses, e.g.,
# RoundHalfTowardZero(), and pass it to build(...) to choose how the bin rounds a half -

"""
    struct RoundHalfTowardZero <: AbstractBinRounding

A tag for the bin rounding that sends a half toward bin `0`: the value `1.5` becomes bin `1`, and the
value `-1.5` becomes bin `-1`. This rounding treats Buy and Sell alike, and the baseline settings in
`studies/src/Settings.jl` use it.
"""
struct RoundHalfTowardZero <: AbstractBinRounding end

"""
    struct RoundHalfDown <: AbstractBinRounding

A tag for the bin rounding that sends a half down, toward Sell: the value `1.5` becomes bin `1`, and the
value `-1.5` becomes bin `-2`.
"""
struct RoundHalfDown <: AbstractBinRounding end

"""
    struct RoundHalfAwayFromZero <: AbstractBinRounding

A tag for the bin rounding that sends a half away from bin `0`: the value `1.5` becomes bin `2`, and the
value `-1.5` becomes bin `-2`. This rounding treats Buy and Sell alike.
"""
struct RoundHalfAwayFromZero <: AbstractBinRounding end

"""
    abstract type AbstractReading end

The family of readings. A reading says what a social trader reads from the traders that it follows: their
intentions from the last step, or their colors. The members are [`ReadIntentions`](@ref) and
[`ReadColors`](@ref). The value that a followed trader shows is called the shown value. The largest shown
value `S` is `1` when intentions are read and `K` when colors are read, with `K = div(colors - 1, 2)`. We
pass a member as the `reading` setting of `build(MySocialMarketModel, ...)`.
"""
abstract type AbstractReading end

# Reading tag types. A tag type has no fields. We create one with empty parentheses, e.g.,
# ReadIntentions(), and pass it to build(...) to choose what a social trader reads -

"""
    struct ReadIntentions <: AbstractReading

A tag for the reading in which a social trader reads the intentions of the traders that it follows. The
shown value of a followed trader is its intention from the last step: Buy (`1`), Hold (`0`), or Sell
(`-1`), so `S = 1`.
"""
struct ReadIntentions <: AbstractReading end

"""
    struct ReadColors <: AbstractReading

A tag for the reading in which a social trader reads the colors of the traders that it follows. The shown
value of a social trader is its color from the last step, from `-K` to `K`, so `S = K`. The shown value of
a price-sensitive trader is `K` times its intention, and the shown value of a trader who entered at the
end of the last step is `0`.
"""
struct ReadColors <: AbstractReading end

"""
    abstract type AbstractFillRule end

The family of fill rules. A fill rule says when an order in the buy queue or the sell queue can trade, with
another player or with the dealer. The members are [`FillAtAnyPrice`](@ref), [`LimitPriceFill`](@ref), and
[`ChanceFill`](@ref). Under `FillAtAnyPrice()`, every order can trade at any price, a player can hold several
orders, and a social player at an end of the ladder returns to color `0` in the next step whether or not its
order filled. Under `LimitPriceFill(tolerance)` and `ChanceFill(chance)`, an order can fail to fill and wait in
its queue, and four rules tie a player to its order, with the colors running from `-K` to `K` and
`K = div(colors - 1, 2)`:

1. A player places a new order only when none of its orders waits in a queue, so a player has at most one
   order in the two queues. A player who cannot back its intention with cash or a share places no order.
2. A social player with an order in a queue stays at its end of the ladder, `K` or `-K`, and shows that color
   and that intention in every step. Neither its base rules nor the news move that player. The exception is a
   step in which the player is forced to sell as a member of the panic group: the player then moves to the
   Sell end `-K`, and a Buy order of that player that waits in the buy queue is canceled.
3. A social player returns to color `0` in the step after its order fills, after its order is removed because
   the player can no longer back the order, or after its order is canceled. An order is canceled when it has
   waited the number of steps of the setting `patience`, so no player waits longer than that number of steps.
4. A social player at an end of the ladder who placed no order, because the player could not back its
   intention, returns to color `0` in the next step.

A player of the panic group, a player forced to sell in a step, intends to sell under all three fill rules,
and a social player of the panic group moves to the Sell end. Under `LimitPriceFill(tolerance)` and
`ChanceFill(chance)`, a Buy order of that player in the buy queue is canceled before the new orders of the step
are placed, so the player can place a Sell order. A price-sensitive player follows rule 1 and has no ladder,
so rules 2 to 4 do not apply to that player. We pass a member as the `fill` setting of
`build(MySocialMarketModel, ...)`.
"""
abstract type AbstractFillRule end

# Fill-rule types. FillAtAnyPrice is a tag type with no fields; LimitPriceFill holds its tolerance, and
# ChanceFill holds its chance. We create one with parentheses, e.g., FillAtAnyPrice() or LimitPriceFill(0.002) -

"""
    struct FillAtAnyPrice <: AbstractFillRule

A tag for the fill rule under which every order can trade at any price. An order carries the limit price `Inf`
(Buy) or `-Inf` (Sell), the market marks no seat as waiting (every entry of the field `waiting` of the market
stays `false`), and a player can hold several orders in the two queues. A social player at an end of the
ladder returns to color `0` in the next step whether or not its order filled. An order still waits in its
queue when the dealer has filled its limit of orders in the step or holds fewer than `2` shares, and the order
is canceled after `patience` steps.
"""
struct FillAtAnyPrice <: AbstractFillRule end

"""
    struct LimitPriceFill <: AbstractFillRule

A fill rule under which each order carries a limit price set by a tolerance. An order placed when the dealer's
price is `P` carries the limit price `L = P ⋅ (1 + tolerance)` for a Buy order and `L = P ⋅ (1 - tolerance)`
for a Sell order. A Buy order trades only at a price at or below its limit price `L`, and a Sell order trades
only at a price at or above its limit price `L`. The price of a trade is the dealer's price when two players
trade with each other, and the dealer's price for one share when the dealer fills the order: `W / (Q - 1)` for
a Buy order and `W / (Q + 1)` for a Sell order, where `W` is the dealer's cash and `Q` is the dealer's shares.
An order that cannot trade waits in its queue, and the four rules of `AbstractFillRule` tie its player to it.
With the tolerance `0`, the dealer fills no order, because the dealer's price for one share is always worse for
the player than the dealer's price, so the players trade only with each other and the price does not move.
With the tolerance `Inf`, every order can trade at any price, and the four rules still tie a player to its
order.

### Fields
- `tolerance::Float64`: the tolerance, `0` or more; `Inf` is allowed. The market builder
  `build(MySocialMarketModel, ...)` checks the range.

### How to create one
Call `LimitPriceFill(0.002)`.
"""
struct LimitPriceFill <: AbstractFillRule
    tolerance::Float64 # the tolerance of the limit price, 0 or more
end

"""
    struct ChanceFill <: AbstractFillRule

A fill rule under which each order in a queue can trade with a fixed chance in each step, whatever the price.
An order carries the limit price `Inf` (Buy) or `-Inf` (Sell). In each step, after the orders that have waited
`patience` steps are canceled, the market takes one uniform draw from the fill stream `fillrng` for each order
of the buy queue, front first, and then for each order of the sell queue. An order can trade in that step,
with another player or with the dealer, when its draw is below `chance`. No other part of the market draws
from the fill stream. An order that cannot trade waits in its queue, and the four rules of `AbstractFillRule`
tie its player to it. The fixed chance is a control for the limit price: the chance can be set so that as
many orders wait as under `LimitPriceFill(tolerance)`, and the wait does not depend on the price.

### Fields
- `chance::Float64`: the chance, from `0` to `1`, that an order in a queue can trade in a step. The market
  builder `build(MySocialMarketModel, ...)` checks the range.

### How to create one
Call `ChanceFill(0.4)`.
"""
struct ChanceFill <: AbstractFillRule
    chance::Float64 # the chance that an order in a queue can trade in a step
end

"""
    mutable struct MySocialMarketModel

The market of traders on a social graph. The market has one seat for each trader of the social graph. A
seat keeps its place in the graph: the traders it follows, its followers, and its attention weights. The
player in a seat is the trader who trades from it, and in an open market a new player takes the seat of a
player who leaves.

A player is social or price-sensitive. A social player has a color from `-K`, the Sell end, to `K`, the
Buy end, with `K = div(number_of_colors - 1, 2)`, and one base rule for each middle color `-K + 1` to
`K - 1`. In each step, a social player reads the traders it follows, their intentions or their colors, as the
reading of the market says, and the base rule for its own color gives a signal, a whole number from `-D` to
`D`, where `D` is the largest step `maxstep`. A Buy signal (positive) moves the color up by the size of the
signal, the Hold signal (`0`) keeps the color, and a Sell signal (negative) moves the color down by the size
of the signal, except that a step that would pass an end of the ladder stops at that end. A social player at
the Buy end intends to buy, a social player at the Sell end intends to sell, and every other social player
intends to hold. Under the fill rule `FillAtAnyPrice()`, a social player at an end returns to color `0` in
the next step. Under the fill rules `LimitPriceFill(tolerance)` and `ChanceFill(chance)`, a social player
whose order waits in a queue stays at its end until the order fills, is removed, or is canceled, and
returns to color `0` in the next step after that, except that a forced panic moves a social player of the
panic group to the Sell end (the four rules of `AbstractFillRule`). A price-sensitive player does not read
the traders its seat follows. It keeps a moving average `P̄` of the price and the average distance `σ` of
the price from `P̄`. With its band width `β`, it intends to buy when the price falls below the band
`P̄ ± β ⋅ σ`, and to sell when the price rises above that band.

Each player holds cash and shares, and an intention becomes an order only when the player can back it.
Orders wait in the buy queue and the sell queue in their order of arrival. The fill rule of the market says
when an order can trade: the orders that can trade under the fill rule trade with each other at the
dealer's price, in their order of arrival, and the dealer fills the orders that are left over and can trade
under the fill rule, at the dealer's price for one share, and sets the price. Each mechanism draws from its
own random stream, a seeded random number generator, so that two runs that differ in one setting use the
same random numbers wherever the two runs agree.

### Fields
- `graph::MySocialGraphModel`: the social graph: whom each seat follows, and its attention weights.
- `dealer::MyDealerModel`: the dealer, which fills the orders that are left over and can trade under the
  fill rule of the market, at its price for one share, and sets the price. The market holds its own copy of
  the dealer that the builder was given, so two markets never share a dealer.
- `number_of_colors::Int64`: the number of colors, an odd number at least `3`.
- `number_of_bins::Int64`: the number of bins, an odd number at least `3`, with
  `(2 ⋅ maxstep + 1)^number_of_bins` at most `2^63 - 1`: at most `39` bins for `maxstep = 1` and `27` bins
  for `maxstep = 2`. A social player reads a bin from `-B` to `B` from the traders it follows, with
  `B = div(number_of_bins - 1, 2)`.
- `maxstep::Int64`: the largest step `D`, a whole number from `1` to `number_of_colors - 2`, which is
  `2K - 1`. A signal of a base rule is a whole number from `-D` to `D`.
- `powers::Vector{Int64}`: the powers of `2 ⋅ maxstep + 1`, from the power `0` to the power
  `number_of_bins`, the weights of the digits of a rule number. Entry `j` is `(2 ⋅ maxstep + 1)^(j - 1)`,
  and the last entry is the number of base rules. The market builder fills it with `_rulepowers(...)`, and a
  step reads the signal of a base rule with it.
- `reading::AbstractReading`: the reading, `ReadIntentions()` or `ReadColors()`: what a social player
  reads from the traders it follows.
- `rules::Matrix{Int64}`: the base rules, of size `N × (number_of_colors - 2)`, where `N` is the number
  of seats. Row `i` and column `s + K` hold the rule number of the player in seat `i` for middle color
  `s`, from `0` to `(2 ⋅ maxstep + 1)^number_of_bins - 1`. The rule numbers are the only stored form of the
  base rules. A price-sensitive player has base rules too, which a step does not use.
- `pricesensitive::Vector{Bool}`: whether the player in each seat is price-sensitive.
- `colors::Vector{Int64}`: the color of the player in each seat, from `-K` to `K`.
- `lastorders::Vector{Int64}`: the intention of the player in each seat in the last step: Buy (`1`),
  Hold (`0`), or Sell (`-1`). Under `ReadIntentions()`, the followers of a seat read this intention, whether
  or not the player could back it with cash or a share. Under `ReadColors()`, they read `lastcolors`. At
  the seat of a player who left at the end of the last step, the entry is Hold (`0`), the intention of the
  new player, so the followers never read the last intention of a player who leaves.
- `lastcolors::Vector{Int64}`: the value that the followers of each seat read in the next step when colors
  are read: the color of a social player, `K` times the intention of a price-sensitive player, and `0` at
  the seat of a player who entered at the end of the last step. The market keeps the entries under both
  readings, and a step reads them only under `ReadColors()`.
- `cash::Vector{Float64}`: the cash of the player in each seat.
- `holdings::Vector{Int64}`: the shares that the player in each seat owns.
- `born::Vector{Int64}`: the step at which the player in each seat entered, `0` for the players who start
  the market.
- `buyqueue::MyQueue{MyOrderModel}`: the Buy orders that wait to fill, in their order of arrival.
- `sellqueue::MyQueue{MyOrderModel}`: the Sell orders that wait to fill, in their order of arrival.
- `waiting::Vector{Bool}`: under the fill rules `LimitPriceFill(tolerance)` and `ChanceFill(chance)`, whether
  the player in each seat has an order in a queue. A new order sets the entry of its seat to `true`, and the
  order sets the entry back to `false` when it leaves its queue: when it fills, when it is rejected, when it is
  canceled, or when its player leaves. Under `FillAtAnyPrice()`, every entry stays `false`, even for a player
  whose order is left in a queue.
- `mayfill::Vector{Bool}`: under the fill rule `ChanceFill(chance)`, whether the order of the player in each
  seat can trade in this step, from the draw of this step. The other two fill rules do not use it, and every
  entry stays `false` under them.
- `news::Float64`: the chance that a social player moves one more color, up or down, in a step.
- `patience::Int64`: the number of steps an order waits before it is canceled.
- `activity::Float64`: the chance that a price-sensitive player acts in a step.
- `windows::Tuple{Float64, Float64}`: the shortest and the longest averaging window, in steps. Each new
  player draws its window uniformly from this range.
- `bands::Tuple{Float64, Float64}`: the narrowest and the widest band width. Each new player draws its
  band width uniformly from this range.
- `window::Vector{Float64}`: the averaging window of the player in each seat, in steps.
- `band::Vector{Float64}`: the band width `β` of the player in each seat.
- `average::Vector{Float64}`: the moving average `P̄` of the price for the player in each seat.
- `spread::Vector{Float64}`: the average distance `σ` of the price from `P̄` for the player in each seat.
- `entrymix::MyEntryMixModel`: the entry mix, the distribution from which a new player draws whether it
  is price-sensitive and its base rules.
- `exitrule::AbstractExitRule`: the exit rule, which says when a player leaves: `NoExit()`,
  `ExitWhenEmpty()`, or `RandomTurnover(chance)`.
- `rounding::AbstractBinRounding`: the bin rounding, `RoundHalfTowardZero()`, `RoundHalfDown()`, or
  `RoundHalfAwayFromZero()`.
- `fill::AbstractFillRule`: the fill rule, which says when an order can trade: `FillAtAnyPrice()`,
  `LimitPriceFill(tolerance)`, or `ChanceFill(chance)`.
- `startcash::Float64`: the cash of a new player.
- `startholdings::Int64`: the shares of a new player.
- `steps::Int64`: the number of steps the market has run.
- `attentionrng::Xoshiro`: the attention stream, which decides whether a player looks at each trader it
  follows.
- `newsrng::Xoshiro`: the news stream, which gives the news.
- `pricerng::Xoshiro`: the activity stream, which decides whether a price-sensitive player acts.
- `orderrng::Xoshiro`: the order stream, which shuffles the new orders of a step.
- `entryseed::UInt64`: the entry seed. Before each entry, `_enter!(...)` reseeds the entry stream from the
  entry seed, the seat, and the step of the entry.
- `entryrng::Xoshiro`: the entry stream, from which each new player draws whether it is price-sensitive,
  its base rules, its window, and its band width. The stream is reseeded before every entry, so the draws
  of a new player depend only on the entry seed, its seat, and its step.
- `turnoverrng::Xoshiro`: the turnover stream, which gives the draw for each seat that decides whether its
  player leaves under the exit rule `RandomTurnover(chance)`. The other exit rules do not draw from it.
- `fillrng::Xoshiro`: the fill stream, which gives the draw for each order in a queue that decides whether
  the order can trade in a step under the fill rule `ChanceFill(chance)`. The other fill rules do not draw from
  it.

The four fields `window`, `band`, `average`, and `spread` have one entry per seat, and a step uses an
entry only where the player in the seat is price-sensitive.

### How to create one
Call `build(MySocialMarketModel, settings)`, defined in Factory.jl, where `settings` is a NamedTuple that
holds every setting of the market. For a social graph `graph`, a dealer `dealer`, and an entry mix `mix`:
```julia
market = build(MySocialMarketModel, (graph = graph, dealer = dealer, entrymix = mix, colors = 5, bins = 9,
    maxstep = 1, news = 0.01, patience = 5, activity = 0.1, windows = (10.0, 40.0), bands = (1.0, 2.0),
    cash = 1000.0, holdings = 10, exitrule = NoExit(), rounding = RoundHalfTowardZero(),
    reading = ReadIntentions(), fill = FillAtAnyPrice(), seed = 1));
```
"""
mutable struct MySocialMarketModel

    # the parts of the market -
    graph::MySocialGraphModel # whom each seat follows
    dealer::MyDealerModel # the dealer that fills the orders left over that can trade, and sets the price
    number_of_colors::Int64 # the number of colors
    number_of_bins::Int64 # the number of bins
    maxstep::Int64 # the largest step D: a signal is a whole number from -D to D
    powers::Vector{Int64} # the powers of 2D + 1, from the power 0 to the power number_of_bins
    reading::AbstractReading # what a social player reads from the traders it follows

    # the players in the seats -
    rules::Matrix{Int64} # seat i, column s + K => the rule number of the base rule for middle color s
    pricesensitive::Vector{Bool} # whether the player in each seat is price-sensitive
    colors::Vector{Int64} # the color of each player
    lastorders::Vector{Int64} # last step's intention of each seat, Hold for a new player: 1 Buy, 0 Hold, -1 Sell
    lastcolors::Vector{Int64} # last step's shown color of each seat: the color, K times the intention, or 0 for a new player
    cash::Vector{Float64} # each player's cash
    holdings::Vector{Int64} # the shares each player owns
    born::Vector{Int64} # the step at which each player entered, 0 at the start

    # the queues -
    buyqueue::MyQueue{MyOrderModel} # Buy orders waiting to fill
    sellqueue::MyQueue{MyOrderModel} # Sell orders waiting to fill
    waiting::Vector{Bool} # whether each seat has an order in a queue; always false under FillAtAnyPrice()
    mayfill::Vector{Bool} # whether the order of each seat can trade in this step under ChanceFill(chance)

    # settings -
    news::Float64 # the chance of a random move of one color
    patience::Int64 # steps an order waits before it is canceled
    activity::Float64 # the chance a price-sensitive player acts in a step

    # the price-sensitive players: the two ranges, and one entry per seat -
    windows::Tuple{Float64, Float64} # the shortest and the longest averaging window
    bands::Tuple{Float64, Float64} # the narrowest and the widest band width
    window::Vector{Float64} # averaging window of each player
    band::Vector{Float64} # band width β of each player
    average::Vector{Float64} # average price P̄ of each player
    spread::Vector{Float64} # average distance σ of the price from P̄

    # the entry mix, the exit rule, the bin rounding, the fill rule, and a new player's cash and shares -
    entrymix::MyEntryMixModel # the distribution from which a new player draws
    exitrule::AbstractExitRule # how players leave
    rounding::AbstractBinRounding # how the bin rounds a half
    fill::AbstractFillRule # when an order can trade
    startcash::Float64 # a new player's cash
    startholdings::Int64 # a new player's shares

    # the step count, one random stream per mechanism, and the entry seed -
    steps::Int64 # the number of steps the market has run
    attentionrng::Xoshiro # whether a player looks at each trader it follows
    newsrng::Xoshiro # the news
    pricerng::Xoshiro # whether a price-sensitive player acts
    orderrng::Xoshiro # the shuffle of the new orders
    entryseed::UInt64 # the entry seed: each entry reseeds entryrng from it, its seat, and its step
    entryrng::Xoshiro # the draws of each new player
    turnoverrng::Xoshiro # the draws of the exit rule RandomTurnover
    fillrng::Xoshiro # the draws of the fill rule ChanceFill

    # empty constructor: new() makes a market with no fields set; build(...) in Factory.jl fills them in -
    MySocialMarketModel() = new()
end
