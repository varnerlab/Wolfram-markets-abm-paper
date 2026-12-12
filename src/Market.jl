# ------------------------------------------------------------------------------------------------ #
# Market.jl
#
# The market of traders on a social graph: the price of the dealer, the entry of a new player into
# a seat, the intentions that the players form in a step, the orders that the intentions become,
# when an order can trade under the fill rule of the market, the players who leave, and the step
# that runs these parts in order. The market has one seat for each trader of the social graph, and
# the player in a seat is the trader who trades from it. An intention uses the one code of the
# package: Buy = 1, Hold = 0, Sell = -1.
#
# Public functions:
#
#   dealerprice(dealer)                             the price of the dealer, its cash divided by its shares
#   neighborhoodbin(total, largest, B, rounding)    the bin, from -B to B, of a social player
#   step!(market, t; panic, leaverlog, colorcount)  runs step t: intentions, orders, fills, then leaving and entering
#
# Private helpers:
#
#   _enter!(market, i, t)                           puts a new player in seat i at step t
#   _updatesocial!(market, orders, panic)           the new color and intention of each social player
#   _updatepricesensitive!(market, orders, panic)   the new intention of each price-sensitive player
#   _orderlimit(rule, side, price)                  the limit price of a new order under a fill rule
#   _tiesplayer(rule)                               whether a fill rule ties a player to its one order
#   _cancelpanicbuys!(market, panic)                cancels the Buy orders of the panic group, when a fill rule ties
#   _placeorders!(market, orders, t)                turns the backed intentions of step t into orders
#   _cancelorders!(market, t)                       cancels the orders that have waited too long
#   _drawfills!(market)                             the draw of each order in a queue under ChanceFill(chance)
#   _cantrade(rule, market, order, price)           whether an order can trade at a price under a fill rule
#   _matchorders!(market)                           trades the Buy and Sell orders that can trade with each other
#   _dealerfill!(market)                            the dealer fills the orders that are left and can trade
#   _dropseatorders!(queue, leaving)                removes the orders of the players who leave
#   _leavers!(rule, market, t, leaving)             marks the players who leave at the end of step t
#   _seattraits(market, i)                          the four traits of the policy of the player in seat i
#   _leaverlog()                                    an empty leaver log: ten typed columns
#   _logleaver!(leaverlog, market, i, t)            adds the player who leaves seat i at step t to the log
#   _countcolors!(colorcount, market)               the number of social players at each color
# ------------------------------------------------------------------------------------------------ #

"""
    dealerprice(dealer::MyDealerModel) -> Float64

Return the price of the dealer, its cash `W` divided by its shares `Q`.

### Arguments
- `dealer::MyDealerModel`: the dealer.

### Returns
- `Float64`: the price `W / Q`.

### Example
```julia
dealer = build(MyDealerModel, (price = 100.0, depth = 5.0, number_of_traders = 225, limit_per_trader = 10 / 225));
dealerprice(dealer)   # 100.0
```
"""
function dealerprice(dealer::MyDealerModel)::Float64

    # the price is the cash divided by the shares, P = W / Q -
    return dealer.cash / dealer.shares
end

"""
    _enter!(market::MySocialMarketModel, i::Int64, t::Int64) -> Nothing

Put a new player in seat `i` at step `t`. The new player keeps the place of the seat in the social graph,
and draws the rest of its settings from the entry stream `market.entryrng`. The function first reseeds the
entry stream from three numbers, the entry seed `market.entryseed`, the seat `i`, and the step `t`. The
three numbers make one 128-bit integer, with the entry seed in the top 64 bits, the seat in the next 32
bits, and the step in the lowest 32 bits:

```julia
key = (UInt128(market.entryseed) << 64) + (UInt128(i) << 32) + UInt128(t)
Random.seed!(market.entryrng, key)
```

Each seat and step below `2^32` gives its own integer `key`, and `Random.seed!(...)` turns each integer into
its own starting state of the stream. The draws of a new player therefore depend only on the entry seed,
its seat, and its step, and not on the entries that came before it. After the reseeding, the function
takes its draws in a fixed order:

1. One uniform draw `u`: the player is price-sensitive when `u < market.entrymix.pricesensitive`, and
   social otherwise.
2. One base rule for each middle color `s`, in increasing order from `-K + 1` to `K - 1`, where
   `K = div(market.number_of_colors - 1, 2)`, each drawn with
   `drawrule(market.entryrng, market.entrymix, s)`.
3. One uniform draw for the averaging window, scaled into the range `market.windows`.
4. One uniform draw for the band width, scaled into the range `market.bands`.

Draws 2 to 4 happen for every player, price-sensitive or social, so that every entry uses the same number
of random numbers, `1 + market.number_of_bins ⋅ (market.number_of_colors - 2) + 2`. The function draws
from no other stream. A step uses the base rules only of a social player, and the window and the band
width only of a price-sensitive player. The new player starts with the cash `market.startcash`, the shares
`market.startholdings`, color `0`, and a Hold intention: the entries `market.lastorders[i]` and
`market.lastcolors[i]` become `0`, so the followers of seat `i` read `0` in the next step, under either
reading, and never the last intention or the last color of a player who left the seat. The entry
`market.born[i]` records the step `t`. The moving average `market.average[i]` of the price starts at the
dealer's price `P`, and the spread `market.spread[i]`, the average distance of the price from the moving
average, starts at `0.01 ⋅ P`. The new player has no order in a queue: the entries
`market.waiting[i]` and `market.mayfill[i]` become `false`. The function does not change the two queues;
the function `step!(...)` removes the orders of the player who left after the new player enters. This
helper is private to the market code; the market builder `build(MySocialMarketModel, ...)` calls it for
every seat at step `0`.

### Arguments
- `market::MySocialMarketModel`: the market; the function changes the entries of seat `i` and the entry
  stream `market.entryrng`.
- `i::Int64`: the seat, from `1` to the number of seats.
- `t::Int64`: the step at which the player enters, from `0`, for the players who start the market, to
  `2^32 - 1`.

### Returns
- `nothing`.

### Throws
- `ArgumentError`: the step `t` is outside `0` to `2^32 - 1`, so it does not fit in the lowest 32 bits of
  the integer `key`.

### Example
```julia
# market comes from build(MySocialMarketModel, ...)
SocialGraphMarkets._enter!(market, 7, 120);   # a new player takes seat 7 at step 120
```
"""
function _enter!(market::MySocialMarketModel, i::Int64, t::Int64)::Nothing

    # check that the step fits in the lowest 32 bits of the key -
    if (t < 0 || t > typemax(UInt32))
        throw(ArgumentError("the step of an entry must be from 0 to 2^32 - 1, but it is $(t)"))
    end

    # initialize -
    K = div(market.number_of_colors - 1, 2) # the colors run from -K to K

    # reseed the entry stream from the entry seed (top 64 bits), the seat (next 32 bits), and the step (lowest 32 bits) -
    key = (UInt128(market.entryseed) << 64) + (UInt128(i) << 32) + UInt128(t)
    Random.seed!(market.entryrng, key)

    # 1. price-sensitive or social: one uniform draw, compared with the chance in the entry mix -
    if (rand(market.entryrng) < market.entrymix.pricesensitive)
        market.pricesensitive[i] = true
    else
        market.pricesensitive[i] = false
    end

    # 2. one base rule for each middle color, in increasing order of color; column s + K holds color s -
    for s in (-K + 1):(K - 1)
        market.rules[i, s + K] = drawrule(market.entryrng, market.entrymix, s)
    end

    # 3. the averaging window, drawn uniformly between the shortest and the longest window -
    (shortest, longest) = market.windows
    market.window[i] = shortest + (longest - shortest) * rand(market.entryrng)

    # 4. the band width, drawn uniformly between the narrowest and the widest band width -
    (narrowest, widest) = market.bands
    market.band[i] = narrowest + (widest - narrowest) * rand(market.entryrng)

    # the budget of a new player: the starting cash and the starting shares -
    market.cash[i] = market.startcash
    market.holdings[i] = market.startholdings

    # a new player starts at color 0 with a Hold intention, and the seat records the step of entry -
    market.colors[i] = 0
    market.lastorders[i] = 0
    market.lastcolors[i] = 0
    market.born[i] = t

    # a new player has no order in a queue, and no draw of the fill stream -
    market.waiting[i] = false
    market.mayfill[i] = false

    # the moving average starts at the dealer's price, and the spread at 1% of that price -
    price = dealerprice(market.dealer)
    market.average[i] = price
    market.spread[i] = 0.01 * price

    # return nothing: the function changes the market in place -
    return nothing
end

"""
    neighborhoodbin(total::Int64, largest::Int64, B::Int64, rounding::RoundHalfTowardZero) -> Int64

Return the bin of a social player, a player who reads the traders it follows, as a whole number from `-B`
to `B`, with halves rounded toward bin `0`. In a step, the player looks at each trader it follows with the
chance of an attention weight, and adds up the shown values of the traders it looks at: their last
intentions, Buy (`1`), Hold (`0`), or Sell (`-1`), under `ReadIntentions()`, or their last colors, from
`-K` to `K`, under `ReadColors()`. The sum `total` then runs from `-largest` to `largest`, where `largest`
is the largest possible sum, `S ⋅ m` for a player that follows `m` traders, with `S` the largest value
that one followed trader can show. The bin is the value `B ⋅ total / largest` rounded to the nearest whole
number. A value exactly halfway between two whole numbers goes toward `0`: the value `1.5` becomes bin `1`,
and the value `-1.5` becomes bin `-1`. The function uses whole-number arithmetic only. A player who follows
no one has `largest` equal to `0` and bin `0`, and when `largest` equals `B`, the bin is the sum `total`
itself.

### Arguments
- `total::Int64`: the sum of the shown values that the player sees, from `-largest` to `largest`.
- `largest::Int64`: the largest possible sum, `0` or more.
- `B::Int64`: the largest bin, `1` or more. The bins run from `-B` to `B`.
- `rounding::RoundHalfTowardZero`: the bin rounding, `RoundHalfTowardZero()`.

### Returns
- `Int64`: the bin, from `-B` to `B`.

### Throws
- `ArgumentError`: `largest` is negative, `B` is less than `1`, or `total` is outside `-largest` to `largest`.

### Example
```julia
neighborhoodbin(3, 8, 4, RoundHalfTowardZero())    # 1: the value 1.5 goes toward 0
neighborhoodbin(-3, 8, 4, RoundHalfTowardZero())   # -1: the value -1.5 goes toward 0
```
"""
function neighborhoodbin(total::Int64, largest::Int64, B::Int64, rounding::RoundHalfTowardZero)::Int64

    # check the arguments: the sum cannot be larger than the largest possible sum, and the bins need B of 1 or more -
    if (largest < 0 || abs(total) > largest)
        throw(ArgumentError("total must be between -largest and largest, but total is $(total) and largest is $(largest)"))
    end
    if (B < 1)
        throw(ArgumentError("B must be 1 or more, but B is $(B)"))
    end

    # a player who follows no one has bin 0 -
    if (largest == 0)
        return 0
    end

    # round x = B ⋅ total / largest with a half toward 0. For x ≥ 0 the bin is ceil(x - 1/2), and for x < 0
    # the bin is floor(x + 1/2). The functions cld(a, b) and fld(a, b) are the ceiling and the floor of a / b, in
    # whole numbers -
    if (total >= 0)
        return cld(2 * B * total - largest, 2 * largest)
    else
        return fld(2 * B * total + largest, 2 * largest)
    end
end

"""
    neighborhoodbin(total::Int64, largest::Int64, B::Int64, rounding::RoundHalfDown) -> Int64

Return the bin of a social player, a player who reads the traders it follows, as a whole number from `-B`
to `B`, with halves rounded down, toward Sell. In a step, the player looks at each trader it follows with
the chance of an attention weight, and adds up the shown values of the traders it looks at: their last
intentions, Buy (`1`), Hold (`0`), or Sell (`-1`), under `ReadIntentions()`, or their last colors, from
`-K` to `K`, under `ReadColors()`. The sum `total` then runs from `-largest` to `largest`, where `largest`
is the largest possible sum, `S ⋅ m` for a player that follows `m` traders, with `S` the largest value
that one followed trader can show. The bin is the value `B ⋅ total / largest` rounded to the nearest whole
number. A value exactly halfway between two whole numbers goes down: the value `1.5` becomes bin `1`, and
the value `-1.5` becomes bin `-2`. The bin is `cld(2 ⋅ B ⋅ total - largest, 2 ⋅ largest)`, the ceiling of
`B ⋅ total / largest - 1/2`, computed in whole numbers. A player who follows no one has `largest` equal to
`0` and bin `0`, and when `largest` equals `B`, the bin is the sum `total` itself.

### Arguments
- `total::Int64`: the sum of the shown values that the player sees, from `-largest` to `largest`.
- `largest::Int64`: the largest possible sum, `0` or more.
- `B::Int64`: the largest bin, `1` or more. The bins run from `-B` to `B`.
- `rounding::RoundHalfDown`: the bin rounding, `RoundHalfDown()`.

### Returns
- `Int64`: the bin, from `-B` to `B`.

### Throws
- `ArgumentError`: `largest` is negative, `B` is less than `1`, or `total` is outside `-largest` to `largest`.

### Example
```julia
neighborhoodbin(3, 8, 4, RoundHalfDown())    # 1: the value 1.5 goes down
neighborhoodbin(-3, 8, 4, RoundHalfDown())   # -2: the value -1.5 goes down, toward Sell
```
"""
function neighborhoodbin(total::Int64, largest::Int64, B::Int64, rounding::RoundHalfDown)::Int64

    # check the arguments: the sum cannot be larger than the largest possible sum, and the bins need B of 1 or more -
    if (largest < 0 || abs(total) > largest)
        throw(ArgumentError("total must be between -largest and largest, but total is $(total) and largest is $(largest)"))
    end
    if (B < 1)
        throw(ArgumentError("B must be 1 or more, but B is $(B)"))
    end

    # a player who follows no one has bin 0 -
    if (largest == 0)
        return 0
    end

    # round x = B ⋅ total / largest with a half down: the bin is ceil(x - 1/2) = cld(2 ⋅ B ⋅ total - largest, 2 ⋅ largest).
    # The function cld(a, b) is the ceiling of a / b, in whole numbers -
    return cld(2 * B * total - largest, 2 * largest)
end

"""
    neighborhoodbin(total::Int64, largest::Int64, B::Int64, rounding::RoundHalfAwayFromZero) -> Int64

Return the bin of a social player, a player who reads the traders it follows, as a whole number from `-B`
to `B`, with halves rounded away from bin `0`. In a step, the player looks at each trader it follows with
the chance of an attention weight, and adds up the shown values of the traders it looks at: their last
intentions, Buy (`1`), Hold (`0`), or Sell (`-1`), under `ReadIntentions()`, or their last colors, from
`-K` to `K`, under `ReadColors()`. The sum `total` then runs from `-largest` to `largest`, where `largest`
is the largest possible sum, `S ⋅ m` for a player that follows `m` traders, with `S` the largest value
that one followed trader can show. The bin is the value `B ⋅ total / largest` rounded to the nearest whole
number. A value exactly halfway between two whole numbers goes away from `0`: the value `1.5` becomes bin
`2`, and the value `-1.5` becomes bin `-2`. The function uses whole-number arithmetic only. A player who
follows no one has `largest` equal to `0` and bin `0`, and when `largest` equals `B`, the bin is the sum
`total` itself.

### Arguments
- `total::Int64`: the sum of the shown values that the player sees, from `-largest` to `largest`.
- `largest::Int64`: the largest possible sum, `0` or more.
- `B::Int64`: the largest bin, `1` or more. The bins run from `-B` to `B`.
- `rounding::RoundHalfAwayFromZero`: the bin rounding, `RoundHalfAwayFromZero()`.

### Returns
- `Int64`: the bin, from `-B` to `B`.

### Throws
- `ArgumentError`: `largest` is negative, `B` is less than `1`, or `total` is outside `-largest` to `largest`.

### Example
```julia
neighborhoodbin(3, 8, 4, RoundHalfAwayFromZero())    # 2: the value 1.5 goes away from 0
neighborhoodbin(-3, 8, 4, RoundHalfAwayFromZero())   # -2: the value -1.5 goes away from 0
```
"""
function neighborhoodbin(total::Int64, largest::Int64, B::Int64, rounding::RoundHalfAwayFromZero)::Int64

    # check the arguments: the sum cannot be larger than the largest possible sum, and the bins need B of 1 or more -
    if (largest < 0 || abs(total) > largest)
        throw(ArgumentError("total must be between -largest and largest, but total is $(total) and largest is $(largest)"))
    end
    if (B < 1)
        throw(ArgumentError("B must be 1 or more, but B is $(B)"))
    end

    # a player who follows no one has bin 0 -
    if (largest == 0)
        return 0
    end

    # round x = B ⋅ total / largest with a half away from 0. For x ≥ 0 the bin is floor(x + 1/2), and for x < 0
    # the bin is ceil(x - 1/2). The functions fld(a, b) and cld(a, b) are the floor and the ceiling of a / b, in
    # whole numbers -
    if (total >= 0)
        return fld(2 * B * total + largest, 2 * largest)
    else
        return cld(2 * B * total - largest, 2 * largest)
    end
end

"""
    _updatesocial!(market::MySocialMarketModel, orders::Vector{Int64}, panic::Union{Nothing, BitVector}) -> Nothing

Form the new color and the new intention of each social player in a step of the market. A social player
is a player who is not price-sensitive, the player in a seat with `market.pricesensitive[i] == false`.
The update is synchronous: every player reads the values that the traders showed in the last step, and the
function never changes them. Under `ReadIntentions()`, the shown values are `market.lastorders`, the
intentions of the last step, and under `ReadColors()`, they are `market.lastcolors`, the colors of the last
step. Under both readings, the entry of the seat of each player who left at the end of the last step is `0`.
The function goes through the seats in seat order. For the player in seat `i`, with the colors running
from `-K` to `K` and `K = div(market.number_of_colors - 1, 2)`:

1. Attention: for each trader in the follow list `market.graph.followed[i]`, in the order of the list,
   one draw `rand(market.attentionrng)`. When the draw is below the attention weight of that trader,
   the player looks at that trader and adds the shown value of that trader to the sum `total`.
2. The bin: `neighborhoodbin(total, S ⋅ length(market.graph.followed[i]), B, market.rounding)`, with
   `B = div(market.number_of_bins - 1, 2)`, and with the largest shown value `S` equal to `1` under
   `ReadIntentions()` and to `K` under `ReadColors()`.
3. The ladder: a player whose order waits in a queue, a seat with `market.waiting[i] == true`, keeps its
   color, `K` or `-K`. Every other player at the Sell end `-K` or the Buy end `K` returns to color `0`. A
   player at a middle color `s`, from `-K + 1` to `K - 1`, moves to the color `clamp(s + signal, -K, K)`,
   where the signal `_rulesignal(market.rules[i, s + K], bin, market.powers, market.maxstep)` of the base
   rule of that player for color `s` is a whole number from `-D` to `D`, with the largest step
   `D = market.maxstep`. A step that would pass an end of the ladder stops at that end.
4. News: one draw `u = rand(market.newsrng)`. With `ν = market.news`, the chance of news, the color moves
   one step up when `u < ν / 2` and one step down when `ν / 2 ≤ u < ν`, and is then kept inside `-K` to
   `K`. News also moves a player who returns to color `0` from an end. News does not move a player whose
   order waits in a queue.
5. Panic: the player in a seat of the panic group, a seat with `panic[i] == true`, moves to the Sell end
   `-K`, whether or not its order waits in a queue.
6. The function stores the color in `market.colors[i]` and writes the intention into `orders[i]`: Buy
   (`1`) at color `K`, Sell (`-1`) at color `-K`, and Hold (`0`) at every other color. A player whose order
   waits therefore keeps its intention too, except a player of the panic group, whom part 5 moves to the
   Sell end.

Under the fill rule `FillAtAnyPrice()`, the market marks no seat as waiting, `market.waiting[i]` is `false` at
every seat, and every player at an end returns to color `0`. Under `LimitPriceFill(tolerance)` and
`ChanceFill(chance)`, a player at an end whose order has left its queue, or who placed no order, returns to
color `0`. Every seat takes its attention draws and its news draw, whatever player it holds and whether or not
its order waits, so that a run and its control use the same random numbers wherever the two runs agree. The
player in a price-sensitive seat discards these draws, and the function leaves the color of that player and
the entry of that seat in `orders` unchanged. This helper is private to the market code.

### Arguments
- `market::MySocialMarketModel`: the market; the function changes `market.colors` and the two random
  streams `market.attentionrng` and `market.newsrng`.
- `orders::Vector{Int64}`: the intentions of this step, one entry per seat; the function writes the
  entries of the social players.
- `panic::Union{Nothing, BitVector}`: the panic group, one entry per seat, `true` for a player who is
  forced to sell in this step, or `nothing` for no panic.

### Returns
- `nothing`.

### Throws
- `ArgumentError`: the base rule that a social player at a middle color uses has a rule number outside `0` to
  `market.powers[end] - 1`, for example a rule number written into `market.rules` for another largest step.

### Example
```julia
# market comes from build(MySocialMarketModel, ...)
orders = fill(0, length(market.colors));
SocialGraphMarkets._updatesocial!(market, orders, nothing);   # a step without a panic group
```
"""
function _updatesocial!(market::MySocialMarketModel, orders::Vector{Int64}, panic::Union{Nothing, BitVector})::Nothing

    # initialize -
    graph = market.graph # whom each seat follows, and its attention weights
    N = length(graph.followed) # the number of seats
    K = div(market.number_of_colors - 1, 2) # the colors run from -K to K
    B = div(market.number_of_bins - 1, 2) # the bins run from -B to B
    powers = market.powers # the powers of 2 * maxstep + 1, the weights of the digits of a rule number
    maxstep = market.maxstep # the largest step D: a signal is a whole number from -D to D
    news = market.news # the chance of news

    # the values that the followed traders showed in the last step, and the largest value that one trader can show -
    shown = market.lastorders # the shown values under ReadIntentions()
    S = 1 # the largest shown value under ReadIntentions()
    if (market.reading isa ReadColors)
        shown = market.lastcolors # the shown values under ReadColors()
        S = K # the largest shown value under ReadColors()
    end

    # go through the seats in seat order -
    for i in 1:N

        # 1. attention: one draw for each trader that seat i follows, in the order of the follow list. When the
        # draw is below the attention weight of a followed trader, the shown value of that trader joins the sum -
        followed = graph.followed[i] # the traders that seat i follows
        weights = graph.attention[i] # the attention weight of each trader that seat i follows
        total = 0 # the sum of the shown values that the player sees
        for k in eachindex(followed)
            if (rand(market.attentionrng) < weights[k])
                total += shown[followed[k]]
            end
        end

        # news: one draw for each seat, social or price-sensitive, so that a run and its control share the stream -
        u = rand(market.newsrng)

        # a price-sensitive player discards its draws, and keeps its color and its entry in orders -
        if (market.pricesensitive[i] == false)

            # 2. the bin, from the sum and the largest sum that seat i can read, S times the number of traders it follows -
            bin = neighborhoodbin(total, S * length(followed), B, market.rounding)

            # 3. the ladder: a player whose order waits keeps its end color, every other end color returns to 0, and a
            # middle color s moves by the signal of its base rule, except that a step that would pass an end of the
            # ladder stops at that end -
            s = market.colors[i] # the color of the player in seat i at the start of the step
            color = 0 # the new color
            if (market.waiting[i] == true) # an order of the player waits in a queue: the player stays at its end
                color = s
            elseif (s == -K || s == K)
                color = 0
            else
                signal = _rulesignal(market.rules[i, s + K], bin, powers, maxstep) # column s + K holds the base rule of color s
                color = clamp(s + signal, -K, K) # a step that would pass an end stops at that end
            end

            # 4. news: one step up when u < news / 2, one step down when news / 2 ≤ u < news, kept between -K and K.
            # The news does not move a player whose order waits -
            if (market.waiting[i] == false)
                if (u < news / 2)
                    color = color + 1
                elseif (u < news)
                    color = color - 1
                end
                color = clamp(color, -K, K)
            end

            # 5. panic: a player in the panic group moves to the Sell end -
            if (panic !== nothing)
                if (panic[i] == true)
                    color = -K
                end
            end

            # 6. store the color, and write the intention: Buy at the Buy end, Sell at the Sell end, Hold otherwise -
            market.colors[i] = color
            if (color == K)
                orders[i] = 1
            elseif (color == -K)
                orders[i] = -1
            else
                orders[i] = 0
            end
        end
    end

    # return nothing: the function changes the market and orders in place -
    return nothing
end

"""
    _updatepricesensitive!(market::MySocialMarketModel, orders::Vector{Int64}, panic::Union{Nothing, BitVector}) -> Nothing

Form the new intention of each price-sensitive player in a step of the market, the player in a seat with
`market.pricesensitive[i] == true`. Each price-sensitive player reads the dealer's price
`P = dealerprice(market.dealer)`. The function goes through the seats in seat order. For the player in
seat `i`, with its averaging window `w = market.window[i]` and its band width `β = market.band[i]`:

1. Activity: one draw `u = rand(market.pricerng)`.
2. The player updates its moving average `P̄ = market.average[i]` of the price to `P̄ + (P - P̄) / w`,
   and then its spread `σ = market.spread[i]`, the average distance of the price from `P̄`, to
   `σ + (|P - P̄| - σ) / w` with the new `P̄`.
3. The player acts when `u < market.activity`, which happens with the chance `market.activity`. A player
   who acts intends to buy (`1`) when the price is below the band, `P < P̄ - β ⋅ σ`, and to sell (`-1`)
   when the price is above the band, `P > P̄ + β ⋅ σ`. A player who does not act, or who sees the price
   inside the band, intends to hold (`0`).
4. The player in a seat of the panic group, a seat with `panic[i] == true`, intends to sell (`-1`).
5. The function writes the intention into `orders[i]`.

Every seat takes its activity draw, whatever player it holds, so that a run and its control use the same
random numbers wherever the two runs agree. The control of a run is a second run on the same social graph,
with the same seed, that differs from the run in one choice, for example a run without the panic group.
The player in a social seat discards the draw, and the function leaves its entry in `orders` unchanged. The
function never changes `market.lastorders`. This helper is private to the market code.

### Arguments
- `market::MySocialMarketModel`: the market; the function changes `market.average`, `market.spread`, and
  the random stream `market.pricerng`.
- `orders::Vector{Int64}`: the intentions of this step, one entry per seat; the function writes the
  entries of the price-sensitive players.
- `panic::Union{Nothing, BitVector}`: the panic group, one entry per seat, `true` for a player who is
  forced to sell in this step, or `nothing` for no panic.

### Returns
- `nothing`.

### Example
```julia
# market comes from build(MySocialMarketModel, ...)
orders = fill(0, length(market.colors));
SocialGraphMarkets._updatepricesensitive!(market, orders, nothing);   # a step without a panic group
```
"""
function _updatepricesensitive!(market::MySocialMarketModel, orders::Vector{Int64}, panic::Union{Nothing, BitVector})::Nothing

    # initialize -
    N = length(market.pricesensitive) # the number of seats
    price = dealerprice(market.dealer) # the dealer's price, which every price-sensitive player reads

    # go through the seats in seat order -
    for i in 1:N

        # 1. activity: one draw for each seat, social or price-sensitive, so that a run and its control share the stream -
        u = rand(market.pricerng)

        # a social player discards the draw, and keeps its entry in orders -
        if (market.pricesensitive[i] == true)

            # 2. update the average P̄, then the spread σ with the new P̄, each a moving average over about window[i] steps -
            market.average[i] = market.average[i] + (price - market.average[i]) / market.window[i]
            market.spread[i] = market.spread[i] + (abs(price - market.average[i]) - market.spread[i]) / market.window[i]

            # 3. with the chance activity, act when the price leaves the band P̄ ± β ⋅ σ; otherwise hold -
            intention = 0 # Hold
            if (u < market.activity)
                if (price < market.average[i] - market.band[i] * market.spread[i]) # below the band: buy
                    intention = 1
                elseif (price > market.average[i] + market.band[i] * market.spread[i]) # above the band: sell
                    intention = -1
                end
            end

            # 4. panic: a player in the panic group sells -
            if (panic !== nothing)
                if (panic[i] == true)
                    intention = -1
                end
            end

            # 5. write the intention -
            orders[i] = intention
        end
    end

    # return nothing: the function changes the market and orders in place -
    return nothing
end

"""
    _orderlimit(rule::AbstractFillRule, side::Int64, price::Float64) -> Float64

Return the limit price of a new order under the fill rules `FillAtAnyPrice()` and `ChanceFill(chance)`:
`Inf` for a Buy order and `-Inf` for a Sell order. Neither fill rule reads the limit price, so the order can
trade at any price. The function `_placeorders!(...)` calls this helper once for each side in each step. This
helper is private to the market code, and its other method covers the fill rule `LimitPriceFill(tolerance)`.

### Arguments
- `rule::AbstractFillRule`: the fill rule of the market, `FillAtAnyPrice()` or `ChanceFill(chance)`.
- `side::Int64`: the side of the order, Buy (`1`) or Sell (`-1`).
- `price::Float64`: the dealer's price when the order is placed, which these two fill rules do not use.

### Returns
- `Float64`: `Inf` for a Buy order, and `-Inf` for a Sell order.

### Example
```julia
SocialGraphMarkets._orderlimit(FillAtAnyPrice(), 1, 100.0)   # Inf
```
"""
function _orderlimit(rule::AbstractFillRule, side::Int64, price::Float64)::Float64

    # a Buy order can pay any price, and a Sell order can take any price -
    if (side == 1)
        return Inf
    else
        return -Inf
    end
end

"""
    _orderlimit(rule::LimitPriceFill, side::Int64, price::Float64) -> Float64

Return the limit price of a new order under the fill rule `LimitPriceFill(tolerance)`, with the dealer's
price `price` when the order is placed: `price ⋅ (1 + rule.tolerance)` for a Buy order and
`price ⋅ (1 - rule.tolerance)` for a Sell order. A Buy order then trades only at a price at or below its limit
price, and a Sell order trades only at a price at or above its limit price. With the tolerance `Inf`, the limit
price is `Inf` for a Buy order and `-Inf` for a Sell order. The function `_placeorders!(...)` calls this helper
once for each side in each step. This helper is private to the market code.

### Arguments
- `rule::LimitPriceFill`: the fill rule of the market, with the tolerance `rule.tolerance`.
- `side::Int64`: the side of the order, Buy (`1`) or Sell (`-1`).
- `price::Float64`: the dealer's price when the order is placed.

### Returns
- `Float64`: the limit price of the order.

### Example
```julia
SocialGraphMarkets._orderlimit(LimitPriceFill(0.01), -1, 100.0)   # 99.0: a Sell order trades at 99 or more
```
"""
function _orderlimit(rule::LimitPriceFill, side::Int64, price::Float64)::Float64

    # a Buy order pays at most the tolerance above the price, and a Sell order takes at least the tolerance below it -
    if (side == 1)
        return price * (1.0 + rule.tolerance)
    else
        return price * (1.0 - rule.tolerance)
    end
end

"""
    _tiesplayer(rule::FillAtAnyPrice) -> Bool

Return whether the fill rule ties a player to its order, as the four rules of `AbstractFillRule` state:
`false` under `FillAtAnyPrice()`. Under this fill rule, a player can hold several orders, the market marks no
seat as waiting, and a social player at an end of the ladder returns to color `0` in the next step whether or
not its order filled. This helper is private to the market code, and its other method covers the other two
fill rules.

### Arguments
- `rule::FillAtAnyPrice`: the fill rule of the market.

### Returns
- `Bool`: `false`.

### Example
```julia
SocialGraphMarkets._tiesplayer(FillAtAnyPrice())   # false
```
"""
function _tiesplayer(rule::FillAtAnyPrice)::Bool

    # every order can trade at any price, and no player waits with its order -
    return false
end

"""
    _tiesplayer(rule::AbstractFillRule) -> Bool

Return whether the fill rule ties a player to its order, as the four rules of `AbstractFillRule` state:
`true` under `LimitPriceFill(tolerance)` and `ChanceFill(chance)`. Under these two fill rules, a new order
sets the entry `market.waiting[i]` of its seat `i` to `true`, the player places no new order while that order
waits, and a social player with a waiting order stays at its end of the ladder unless a forced panic moves it
to the Sell end. This helper is private to the market code.

### Arguments
- `rule::AbstractFillRule`: the fill rule of the market, `LimitPriceFill(tolerance)` or `ChanceFill(chance)`.

### Returns
- `Bool`: `true`.

### Example
```julia
SocialGraphMarkets._tiesplayer(LimitPriceFill(0.002))   # true
```
"""
function _tiesplayer(rule::AbstractFillRule)::Bool

    # an order can fail to fill, and its player waits with it -
    return true
end

"""
    _cancelpanicbuys!(market::MySocialMarketModel, panic::BitVector) -> Int64

Cancel the Buy orders of the players of the panic group, the seats with `panic[i] == true`, under the fill
rules `LimitPriceFill(tolerance)` and `ChanceFill(chance)`. Under these two fill rules, a player has at most
one order in the two queues and places no new order while that order waits, and a player of the panic group
is forced to sell in this step, so its waiting Buy order would keep it from placing a Sell order. The function
first sets `market.waiting[order.trader]` to `false` for each Buy order of the panic group, and then removes
those orders with one pass over the buy queue (`_dropseatorders!(...)`), so the other orders keep their order
of arrival. A Sell order of the panic group stays in the sell queue, and its player keeps waiting. The function
`step!(...)` calls this helper after the intentions of the step are formed and before the new orders are
placed, and only under the two fill rules that tie a player to its order (`_tiesplayer(...)`); under
`FillAtAnyPrice()`, the Buy orders of the panic group stay in the buy queue. This helper is private to the
market code.

### Arguments
- `market::MySocialMarketModel`: the market; the function changes the buy queue and `market.waiting`.
- `panic::BitVector`: the panic group, one entry per seat, `true` for a player who is forced to sell in this
  step.

### Returns
- `Int64`: the number of Buy orders canceled.

### Example
```julia
# market comes from build(MySocialMarketModel, ...) with fill = LimitPriceFill(0.002)
panic = falses(length(market.cash));
panic[7] = true;   # the player in seat 7 is forced to sell
SocialGraphMarkets._cancelpanicbuys!(market, panic);   # 1 when the Buy order of seat 7 waits in the buy queue
```
"""
function _cancelpanicbuys!(market::MySocialMarketModel, panic::BitVector)::Int64

    # each player of the panic group whose Buy order leaves the buy queue no longer waits -
    for order in market.buyqueue.items
        if (panic[order.trader] == true)
            market.waiting[order.trader] = false
        end
    end

    # remove the Buy orders of the panic group with one pass over the buy queue, and return their number -
    return _dropseatorders!(market.buyqueue, panic)
end

"""
    _placeorders!(market::MySocialMarketModel, orders::Vector{Int64}, t::Int64) -> NamedTuple

Turn the intentions of step `t` into orders at the backs of the two queues. An order asks to buy or to sell
one share, and carries the limit price that `_orderlimit(market.fill, side, P)` gives, where
`P = dealerprice(market.dealer)` is the dealer's price before the fills of the step: `P ⋅ (1 + tolerance)` for
a Buy order and `P ⋅ (1 - tolerance)` for a Sell order under the fill rule `LimitPriceFill(tolerance)`, and
`Inf` (Buy) or `-Inf` (Sell) under `FillAtAnyPrice()` and `ChanceFill(chance)`. The function visits the seats
in a random order, and for the player in seat `i`:

1. A player whose order waits in a queue, a seat with `market.waiting[i] == true`, places no order, and its
   intention is not counted as rejected. Under `FillAtAnyPrice()`, the market marks no seat as waiting.
2. A Buy intention (`1`) becomes the Buy order `MyOrderModel(i, 1, t, L)`, with the limit price `L`, at the
   back of `market.buyqueue` when the player has the cash for one share at the dealer's price,
   `market.cash[i] >= P`.
3. A Sell intention (`-1`) becomes the Sell order `MyOrderModel(i, -1, t, L)` at the back of
   `market.sellqueue` when the player owns at least one share, `market.holdings[i] >= 1`.
4. A Buy or Sell intention that the player cannot back with cash or a share is rejected, and places no
   order. A Hold intention (`0`) places no order.

Under `LimitPriceFill(tolerance)` and `ChanceFill(chance)`, a new order sets `market.waiting[i]` to `true`,
so the player places no second order while the first waits. Under `FillAtAnyPrice()`, the function leaves
`market.waiting` unchanged, and a player can hold several orders.

The random order of the visits is a Fisher-Yates shuffle of the `N` seats of the market, drawn from the
random stream `market.orderrng`: for each position `k` from `N` down to `2`, one uniform draw picks a
position from `1` to `k`, and the seats at the two positions swap places. The shuffle takes `N - 1` draws
in every step, whatever the intentions are, so that a run and a second run that differs in one setting use
the same random numbers in the shuffle. The
function never changes `orders`, `market.lastorders`, or `market.lastcolors`: the followers of a seat read
the intention or the color of its player in the next step, whether or not the player could back that
intention, unless the player leaves at the end of the step. This helper is private to the market code.

### Arguments
- `market::MySocialMarketModel`: the market; the function changes the two queues, `market.waiting`, and the
  random stream `market.orderrng`.
- `orders::Vector{Int64}`: the intentions of step `t`, one entry per seat: Buy (`1`), Hold (`0`), or
  Sell (`-1`).
- `t::Int64`: the step, which each new order records.

### Returns
- `NamedTuple`: the fields `buys`, the number of new Buy orders, `sells`, the number of new Sell orders,
  and `rejected`, the number of Buy and Sell intentions that the players could not back. The intention of a
  player whose order waits is not counted.

### Example
```julia
# market comes from build(MySocialMarketModel, ...), and orders holds the intentions of step 12
placed = SocialGraphMarkets._placeorders!(market, orders, 12);
placed.buys   # the number of new Buy orders
```
"""
function _placeorders!(market::MySocialMarketModel, orders::Vector{Int64}, t::Int64)::NamedTuple

    # initialize -
    N = length(market.cash) # the number of seats
    price = dealerprice(market.dealer) # the dealer's price, which a Buy order must cover
    buys = 0 # the new Buy orders
    sells = 0 # the new Sell orders
    rejected = 0 # the intentions that the players cannot back

    # the fill rule: the limit prices of the new orders of this step, and whether a new order ties its player to it -
    buylimit = _orderlimit(market.fill, 1, price) # the limit price of each new Buy order
    selllimit = _orderlimit(market.fill, -1, price) # the limit price of each new Sell order
    ties = _tiesplayer(market.fill) # true under LimitPriceFill(tolerance) and ChanceFill(chance)

    # shuffle the seats: for each position k from N down to 2, one uniform draw picks a position j from 1 to k,
    # and the seats at positions j and k swap places. The shuffle takes N - 1 draws, whatever the intentions are -
    visits = collect(1:N) # the seats in the order of the visits
    for k in N:-1:2
        j = 1 + floor(Int64, rand(market.orderrng) * k) # a position from 1 to k, each with the chance 1 / k
        seat = visits[k]
        visits[k] = visits[j]
        visits[j] = seat
    end

    # visit the seats in the shuffled order: a Buy or a Sell intention becomes an order when the player can back it,
    # and a player whose order waits places no order -
    for k in 1:N
        i = visits[k] # the seat of the k-th visit
        if (market.waiting[i] == false) # no order of this player waits in a queue
            if (orders[i] == 1) # a Buy intention needs the cash for one share at the dealer's price
                if (market.cash[i] >= price)
                    push!(market.buyqueue, MyOrderModel(i, 1, t, buylimit))
                    buys += 1
                    if (ties == true) # the player now waits with its order
                        market.waiting[i] = true
                    end
                else
                    rejected += 1
                end
            elseif (orders[i] == -1) # a Sell intention needs one share to sell
                if (market.holdings[i] >= 1)
                    push!(market.sellqueue, MyOrderModel(i, -1, t, selllimit))
                    sells += 1
                    if (ties == true) # the player now waits with its order
                        market.waiting[i] = true
                    end
                else
                    rejected += 1
                end
            end
        end
    end

    # return the counts of this step -
    return (buys = buys, sells = sells, rejected = rejected)
end

"""
    _cancelorders!(market::MySocialMarketModel, t::Int64) -> Int64

Cancel the orders that have waited `market.patience` steps or more at step `t`. An order placed at step `s`
is canceled at step `t` when `t - s >= market.patience`. The orders join each queue in the order of their
steps, and an order that cannot trade keeps its place, so the oldest orders are at the front of each queue.
The function removes orders from the front of the buy queue until the front order has waited fewer than
`market.patience` steps or the buy queue is empty, and then does the same for the sell queue. Each canceled
order sets `market.waiting[order.trader]` to `false`, so under the fill rules `LimitPriceFill(tolerance)` and
`ChanceFill(chance)` its social player returns to color `0` in the next step. Under `FillAtAnyPrice()`, the
entries of `market.waiting` are `false` already. The cost grows in proportion to the number of orders
canceled. This helper is private to the market code.

### Arguments
- `market::MySocialMarketModel`: the market; the function changes the two queues and `market.waiting`.
- `t::Int64`: the step.

### Returns
- `Int64`: the number of orders canceled, over both queues.

### Example
```julia
# market comes from build(MySocialMarketModel, ...), with orders in its queues
canceled = SocialGraphMarkets._cancelorders!(market, 12);   # the orders of step 7 and earlier, when patience is 5
```
"""
function _cancelorders!(market::MySocialMarketModel, t::Int64)::Int64

    # initialize -
    canceled = 0 # the orders canceled

    # cancel from the front of the buy queue while the front order has waited patience steps or more; the player of a
    # canceled order no longer waits -
    while (isempty(market.buyqueue) == false)
        if (t - peek(market.buyqueue).step < market.patience) # the front order is young enough, and so is every order behind it
            break
        end
        order = popfirst!(market.buyqueue)
        market.waiting[order.trader] = false
        canceled += 1
    end

    # cancel from the front of the sell queue in the same way -
    while (isempty(market.sellqueue) == false)
        if (t - peek(market.sellqueue).step < market.patience) # the front order is young enough, and so is every order behind it
            break
        end
        order = popfirst!(market.sellqueue)
        market.waiting[order.trader] = false
        canceled += 1
    end

    # return the number of orders canceled -
    return canceled
end

"""
    _drawfills!(market::MySocialMarketModel) -> Nothing

Take the draws of the fill rule `ChanceFill(chance)` for the orders in the two queues. Under this fill rule,
the function takes one uniform draw `u = rand(market.fillrng)` for each order of the buy queue, front first,
and then for each order of the sell queue, and sets `market.mayfill[order.trader]` to `true` when
`u < chance`, which happens with the chance `chance`, and to `false` otherwise. An order can then trade in
this step only when the entry of its trader is `true` (`_cantrade(...)`). Under this fill rule, a player has
at most one order in the two queues, so each entry belongs to one order. Under the fill rules
`FillAtAnyPrice()` and `LimitPriceFill(tolerance)`, the function draws nothing and changes nothing. No other
part of the market draws from the fill stream `market.fillrng`. The function `step!(...)` calls this helper
after `_cancelorders!(...)` and before `_matchorders!(...)`, so the canceled orders take no draw and the new
orders of the step take one. This helper is private to the market code.

### Arguments
- `market::MySocialMarketModel`: the market; under `ChanceFill(chance)`, the function changes
  `market.mayfill` and the random stream `market.fillrng`.

### Returns
- `nothing`.

### Example
```julia
# market comes from build(MySocialMarketModel, ...) with fill = ChanceFill(0.4), with orders in its queues
SocialGraphMarkets._drawfills!(market);   # one draw for each order in the two queues
```
"""
function _drawfills!(market::MySocialMarketModel)::Nothing

    # only the fill rule ChanceFill(chance) draws; under the other two fill rules the function does nothing -
    rule = market.fill # the fill rule of the market
    if (rule isa ChanceFill)

        # one draw for each order of the buy queue, front first: the order can trade when its draw is below the chance -
        for order in market.buyqueue.items
            if (rand(market.fillrng) < rule.chance)
                market.mayfill[order.trader] = true
            else
                market.mayfill[order.trader] = false
            end
        end

        # then one draw for each order of the sell queue, front first -
        for order in market.sellqueue.items
            if (rand(market.fillrng) < rule.chance)
                market.mayfill[order.trader] = true
            else
                market.mayfill[order.trader] = false
            end
        end
    end

    # return nothing: the function changes the market in place -
    return nothing
end

"""
    _cantrade(rule::FillAtAnyPrice, market::MySocialMarketModel, order::MyOrderModel, price::Float64) -> Bool

Return whether `order` can trade at the price `price` under the fill rule `FillAtAnyPrice()`: always `true`,
because every order can trade at any price. The functions `_matchorders!(...)` and `_dealerfill!(...)` call
this helper for each order they look at. This helper is private to the market code, and each of the other two
fill rules has its own method.

### Arguments
- `rule::FillAtAnyPrice`: the fill rule of the market.
- `market::MySocialMarketModel`: the market; the function does not change it.
- `order::MyOrderModel`: the order.
- `price::Float64`: the price of the trade: the dealer's price for a trade between two players, or the
  dealer's price for one share for a fill by the dealer.

### Returns
- `Bool`: `true`.

### Example
```julia
# market comes from build(MySocialMarketModel, ...) with fill = FillAtAnyPrice()
SocialGraphMarkets._cantrade(market.fill, market, MyOrderModel(7, 1, 12, Inf), 250.0)   # true
```
"""
function _cantrade(rule::FillAtAnyPrice, market::MySocialMarketModel, order::MyOrderModel, price::Float64)::Bool

    # every order can trade at any price -
    return true
end

"""
    _cantrade(rule::LimitPriceFill, market::MySocialMarketModel, order::MyOrderModel, price::Float64) -> Bool

Return whether `order` can trade at the price `price` under the fill rule `LimitPriceFill(tolerance)`: a Buy
order can trade when the price is at or below its limit price, `order.limit >= price`, and a Sell order can
trade when the price is at or above its limit price, `order.limit <= price`. The functions
`_matchorders!(...)` and `_dealerfill!(...)` call this helper for each order they look at. This helper is
private to the market code.

### Arguments
- `rule::LimitPriceFill`: the fill rule of the market.
- `market::MySocialMarketModel`: the market; the function does not change it.
- `order::MyOrderModel`: the order, with its limit price `order.limit`.
- `price::Float64`: the price of the trade: the dealer's price for a trade between two players, or the
  dealer's price for one share for a fill by the dealer.

### Returns
- `Bool`: `true` when the price is inside the limit price of the order.

### Example
```julia
# market comes from build(MySocialMarketModel, ...) with fill = LimitPriceFill(0.01)
SocialGraphMarkets._cantrade(market.fill, market, MyOrderModel(7, -1, 12, 99.0), 99.7)   # true: 99.7 ≥ 99
```
"""
function _cantrade(rule::LimitPriceFill, market::MySocialMarketModel, order::MyOrderModel, price::Float64)::Bool

    # a Buy order trades at or below its limit price, and a Sell order at or above its limit price -
    if (order.side == 1)
        return (order.limit >= price)
    else
        return (order.limit <= price)
    end
end

"""
    _cantrade(rule::ChanceFill, market::MySocialMarketModel, order::MyOrderModel, price::Float64) -> Bool

Return whether `order` can trade in this step under the fill rule `ChanceFill(chance)`: the entry
`market.mayfill[order.trader]`, which the draw of the order in this step set (`_drawfills!(...)`). The price
`price` does not matter under this fill rule. The functions `_matchorders!(...)` and `_dealerfill!(...)` call
this helper for each order they look at. This helper is private to the market code.

### Arguments
- `rule::ChanceFill`: the fill rule of the market.
- `market::MySocialMarketModel`: the market; the function does not change it.
- `order::MyOrderModel`: the order.
- `price::Float64`: the price of the trade, which this fill rule does not use.

### Returns
- `Bool`: `true` when the draw of the order in this step was below the chance of the fill rule.

### Example
```julia
# market comes from build(MySocialMarketModel, ...) with fill = ChanceFill(0.4), after _drawfills!(market)
SocialGraphMarkets._cantrade(market.fill, market, peek(market.buyqueue), 100.0)   # the draw of the front Buy order
```
"""
function _cantrade(rule::ChanceFill, market::MySocialMarketModel, order::MyOrderModel, price::Float64)::Bool

    # the draw of this step decides, whatever the price -
    return market.mayfill[order.trader]
end

"""
    _matchorders!(market::MySocialMarketModel) -> NamedTuple

Trade the Buy orders and the Sell orders of the two queues with each other, one pair at a time, in their order
of arrival. Each trade is one share at the dealer's price `P = dealerprice(market.dealer)`, which the buyer
pays to the seller. A trade between two players does not change the dealer, so the price `P` stays fixed
while the orders match. The function goes through the two queues front first. An order that cannot trade at
the price `P` under the fill rule of the market, an order with
`_cantrade(market.fill, market, order, P) == false`, is passed over and keeps its place in its queue. Under
`FillAtAnyPrice()`, every order can trade, so the orders at the fronts of the two queues trade. For the
first Buy order and the first Sell order that can trade:

1. A trader does not trade with itself. When the two orders belong to the same trader, the older order is
   canceled; the Buy order is canceled when the two orders have the same step. Only under `FillAtAnyPrice()`
   can a trader hold two orders.
2. When the buyer no longer has the cash `P`, the Buy order is removed and counted as rejected.
3. When the seller no longer owns a share, the Sell order is removed and counted as rejected.
4. Otherwise both orders are removed, and the buyer pays `P` to the seller for one share.

The function stops at the end of either queue. A player can lose cash or shares after it places an order, and
the price can move, so checks 2 and 3 run again at the time of the trade. Every order that leaves a queue sets
`market.waiting[order.trader]` to `false`, so under the fill rules `LimitPriceFill(tolerance)` and
`ChanceFill(chance)` its social player returns to color `0` in the next step. The function makes one pass over
each queue: the kept orders move forward to the first free places, in their order of arrival, and each queue
is then cut after its last kept order, so the cost grows in proportion to the number of orders in the two
queues. This helper is private to the market code.

### Arguments
- `market::MySocialMarketModel`: the market; the function changes the two queues, `market.cash`,
  `market.holdings`, and `market.waiting`.

### Returns
- `NamedTuple`: the fields `matched`, the number of pairs of orders that traded, `canceled`, the number of
  orders canceled because a trader's own orders met, and `rejected`, the number of orders removed because
  the trader could no longer back them.

### Example
```julia
# market comes from build(MySocialMarketModel, ...), with orders in its queues
result = SocialGraphMarkets._matchorders!(market);
result.matched   # the number of pairs that traded
```
"""
function _matchorders!(market::MySocialMarketModel)::NamedTuple

    # initialize -
    price = dealerprice(market.dealer) # the price of every trade; a trade between players leaves the dealer alone
    rule = market.fill # the fill rule, which says whether an order can trade at the price
    buys = market.buyqueue.items # the stored Buy orders, the front of the buy queue first
    sells = market.sellqueue.items # the stored Sell orders, the front of the sell queue first
    b = 1 # the place of the next Buy order to look at
    s = 1 # the place of the next Sell order to look at
    keptbuys = 0 # the Buy orders kept so far; the next kept Buy order moves to place keptbuys + 1
    keptsells = 0 # the Sell orders kept so far; the next kept Sell order moves to place keptsells + 1
    matched = 0 # the pairs of orders that traded
    canceled = 0 # the orders canceled because a trader's own orders met
    rejected = 0 # the orders whose traders can no longer back them

    # go through the two queues front first, until the end of one queue -
    while (b <= length(buys) && s <= length(sells))
        buy = buys[b] # the next Buy order
        sell = sells[s] # the next Sell order

        if (_cantrade(rule, market, buy, price) == false) # the Buy order cannot trade at the price: it keeps its place
            keptbuys += 1
            buys[keptbuys] = buy
            b += 1
        elseif (_cantrade(rule, market, sell, price) == false) # the Sell order cannot trade at the price: it keeps its place
            keptsells += 1
            sells[keptsells] = sell
            s += 1
        elseif (buy.trader == sell.trader) # 1. a trader does not trade with itself: cancel the older order
            if (buy.step <= sell.step) # the Buy order is the older one, or the two orders have the same step
                market.waiting[buy.trader] = false
                b += 1
            else # the Sell order is the older one
                market.waiting[sell.trader] = false
                s += 1
            end
            canceled += 1
        elseif (market.cash[buy.trader] < price) # 2. the buyer cannot pay: remove the Buy order
            market.waiting[buy.trader] = false
            b += 1
            rejected += 1
        elseif (market.holdings[sell.trader] < 1) # 3. the seller has no share: remove the Sell order
            market.waiting[sell.trader] = false
            s += 1
            rejected += 1
        else # 4. the buyer pays the seller for one share, and both orders leave their queues
            market.cash[buy.trader] = market.cash[buy.trader] - price
            market.holdings[buy.trader] = market.holdings[buy.trader] + 1
            market.cash[sell.trader] = market.cash[sell.trader] + price
            market.holdings[sell.trader] = market.holdings[sell.trader] - 1
            market.waiting[buy.trader] = false
            market.waiting[sell.trader] = false
            b += 1
            s += 1
            matched += 1
        end
    end

    # the orders not looked at keep their places, behind the kept orders, and each vector is cut after its last kept order -
    for k in b:length(buys)
        keptbuys += 1
        buys[keptbuys] = buys[k]
    end
    resize!(buys, keptbuys)
    for k in s:length(sells)
        keptsells += 1
        sells[keptsells] = sells[k]
    end
    resize!(sells, keptsells)

    # return the counts of this step -
    return (matched = matched, canceled = canceled, rejected = rejected)
end

"""
    _dealerfill!(market::MySocialMarketModel) -> NamedTuple

Let the dealer fill the orders that are left in the two queues, one share at a time, up to
`market.dealer.limit` filled orders in a step, counted over Buy and Sell orders together. The dealer goes
through the buy queue, front first, and then through the sell queue, front first. The dealer never sells its
last share: when the dealer holds fewer than `2` shares, it stops filling orders for the step before it looks
at the next Buy order, and that order and every order behind it in the two queues stay in their queues. For
each order, the dealer's price for one share keeps the product `W ⋅ Q` of the dealer's cash `W` and the
dealer's shares `Q` fixed: `W / (Q - 1)` for a Buy order and `W / (Q + 1)` for a Sell order. An order that
cannot trade at that price under the fill rule of the market, an order with
`_cantrade(market.fill, market, order, price) == false`, is passed over and keeps its place in its queue.
Under `FillAtAnyPrice()`, every order can trade. For an order that can trade:

1. A Buy order: the dealer sells one share for `W / (Q - 1)`, and then holds `Q - 1` shares and the cash
   `W + W / (Q - 1)`. When the buyer does not have the cash `W / (Q - 1)`, the Buy order is removed and
   counted as rejected.
2. A Sell order: the dealer buys one share for `W / (Q + 1)`, and then holds `Q + 1` shares and the cash
   `W - W / (Q + 1)`. When the seller no longer owns a share, the Sell order is removed and counted as
   rejected.

A rejected order does not count toward the limit. Every order that leaves a queue sets
`market.waiting[order.trader]` to `false`, so under the fill rules `LimitPriceFill(tolerance)` and
`ChanceFill(chance)` its social player returns to color `0` in the next step. The product `W ⋅ Q` stays fixed,
so the dealer's price `W / Q = (W ⋅ Q) / Q²` depends only on the dealer's shares: after a net sale of `x`
shares, the price is `P ⋅ (Q / (Q - x))²`, where `P` and `Q` are the price and the shares before the fills.
The function makes one pass over each queue, or less when it stops, and the kept orders stay in their order of
arrival, so the cost grows in proportion to the number of orders in the two queues. This helper is private to
the market code.

### Arguments
- `market::MySocialMarketModel`: the market; the function changes the two queues, `market.cash`,
  `market.holdings`, `market.waiting`, and the cash and the shares of `market.dealer`.

### Returns
- `NamedTuple`: the fields `net`, the number of shares the dealer sold to traders minus the number it bought
  from traders, `filled`, the number of orders the dealer filled, and `rejected`, the number of orders
  removed because the trader could no longer back them.

### Example
```julia
# market comes from build(MySocialMarketModel, ...), after the orders of the step have matched
filled = SocialGraphMarkets._dealerfill!(market);
filled.net   # the shares the dealer sold minus the shares it bought
```
"""
function _dealerfill!(market::MySocialMarketModel)::NamedTuple

    # initialize -
    dealer = market.dealer # the dealer
    rule = market.fill # the fill rule, which says whether an order can trade at the dealer's price for one share
    net = 0 # the shares the dealer sells: one for each Buy order it fills, minus one for each Sell order
    filled = 0 # the orders the dealer has filled in this step
    rejected = 0 # the orders whose traders can no longer back them
    stopped = false # true when the dealer holds fewer than 2 shares and stops filling for this step

    # 1. the buy queue, front first, until the dealer has filled limit orders or stops for this step -
    buys = market.buyqueue.items # the stored Buy orders, the front of the buy queue first
    kept = 0 # the Buy orders kept so far; the next kept Buy order moves to place kept + 1
    b = 1 # the place of the next Buy order to look at
    while (b <= length(buys) && filled < dealer.limit)

        # the dealer never sells its last share: with fewer than 2 shares, it stops filling for this step -
        if (dealer.shares - 1.0 < 1.0)
            stopped = true
            break
        end

        # the price of one share keeps W ⋅ Q fixed: W / (Q - 1) -
        order = buys[b] # the next Buy order
        b += 1
        fillprice = dealer.cash / (dealer.shares - 1.0)
        if (_cantrade(rule, market, order, fillprice) == false) # the order cannot trade at this price: it keeps its place
            kept += 1
            buys[kept] = order
        elseif (market.cash[order.trader] < fillprice) # the buyer cannot pay: the order is rejected
            market.waiting[order.trader] = false
            rejected += 1
        else # the buyer pays the dealer for one share
            market.cash[order.trader] = market.cash[order.trader] - fillprice
            market.holdings[order.trader] = market.holdings[order.trader] + 1
            dealer.cash = dealer.cash + fillprice
            dealer.shares = dealer.shares - 1.0
            market.waiting[order.trader] = false
            net += 1
            filled += 1
        end
    end

    # the Buy orders not looked at keep their places, behind the kept orders, and the vector is cut after the last one -
    for k in b:length(buys)
        kept += 1
        buys[kept] = buys[k]
    end
    resize!(buys, kept)

    # 2. the sell queue, front first, until the dealer has filled limit orders, unless the dealer has stopped -
    sells = market.sellqueue.items # the stored Sell orders, the front of the sell queue first
    kept = 0 # the Sell orders kept so far; the next kept Sell order moves to place kept + 1
    s = 1 # the place of the next Sell order to look at
    if (stopped == false)
        while (s <= length(sells) && filled < dealer.limit)

            # the price of one share keeps W ⋅ Q fixed: W / (Q + 1) -
            order = sells[s] # the next Sell order
            s += 1
            fillprice = dealer.cash / (dealer.shares + 1.0)
            if (_cantrade(rule, market, order, fillprice) == false) # the order cannot trade at this price: it keeps its place
                kept += 1
                sells[kept] = order
            elseif (market.holdings[order.trader] < 1) # the seller has no share: the order is rejected
                market.waiting[order.trader] = false
                rejected += 1
            else # the dealer pays the seller for one share
                market.cash[order.trader] = market.cash[order.trader] + fillprice
                market.holdings[order.trader] = market.holdings[order.trader] - 1
                dealer.cash = dealer.cash - fillprice
                dealer.shares = dealer.shares + 1.0
                market.waiting[order.trader] = false
                net -= 1
                filled += 1
            end
        end
    end

    # the Sell orders not looked at keep their places, behind the kept orders, and the vector is cut after the last one -
    for k in s:length(sells)
        kept += 1
        sells[kept] = sells[k]
    end
    resize!(sells, kept)

    # return the counts of this step -
    return (net = net, filled = filled, rejected = rejected)
end

"""
    _dropseatorders!(queue::MyQueue{MyOrderModel}, leaving::BitVector) -> Int64

Remove from `queue` every order whose trader is marked in `leaving`, the orders with
`leaving[order.trader] == true`, and keep the other orders in their order of arrival. The function makes
one pass over `queue.items`, the vector in which the queue stores its orders with the front first. Each
kept order moves forward to the first free place, behind the orders already kept, and the vector is then
cut after the last kept order. The cost grows in proportion to the number of orders in the queue, whatever
the number of marked traders. In an open market, the orders of the players who leave are removed with this
helper, so that a new player never pays for the orders of the player who held its seat before. The function
`_cancelpanicbuys!(...)` also calls this helper on the buy queue, with the panic group as the marks. This
helper is private to the market code.

### Arguments
- `queue::MyQueue{MyOrderModel}`: the buy queue or the sell queue; the function changes it in place.
- `leaving::BitVector`: one entry per seat, `true` for a trader whose orders the function removes.

### Returns
- `Int64`: the number of orders removed.

### Example
```julia
# market comes from build(MySocialMarketModel, ...)
leaving = falses(length(market.cash));
leaving[7] = true;   # the player in seat 7 leaves
SocialGraphMarkets._dropseatorders!(market.buyqueue, leaving);   # the number of Buy orders removed
```
"""
function _dropseatorders!(queue::MyQueue{MyOrderModel}, leaving::BitVector)::Int64

    # initialize -
    items = queue.items # the stored orders, the front of the queue first
    kept = 0 # the orders kept so far; the next kept order moves to place kept + 1
    removed = 0 # the orders removed

    # one pass from the front to the back: an order of a marked trader is removed, and every other order moves
    # forward to the first free place, so the kept orders stay in their order of arrival -
    for k in eachindex(items)
        order = items[k]
        if (leaving[order.trader] == true) # an order of a player who leaves
            removed += 1
        else
            kept += 1
            items[kept] = order
        end
    end

    # cut the vector after the last kept order -
    resize!(items, kept)

    # return the number of orders removed -
    return removed
end

"""
    _leavers!(rule::NoExit, market::MySocialMarketModel, t::Int64, leaving::BitVector) -> Int64

Mark the seats whose players leave at the end of step `t` under the exit rule `NoExit()`, the rule of a
closed market. No player leaves a closed market, so the function sets every entry of `leaving` to `false`
and draws no random numbers. The function `step!(...)` calls this helper after the dealer's fills of step
`t`. This helper is private to the market code.

### Arguments
- `rule::NoExit`: the exit rule of a closed market.
- `market::MySocialMarketModel`: the market; the function does not change it.
- `t::Int64`: the step.
- `leaving::BitVector`: one entry per seat; the function sets every entry to `false`.

### Returns
- `Int64`: the number of players who leave, always `0`.

### Example
```julia
# market comes from build(MySocialMarketModel, ...) with exitrule = NoExit()
leaving = falses(length(market.cash));
SocialGraphMarkets._leavers!(market.exitrule, market, 12, leaving);   # 0: no player leaves a closed market
```
"""
function _leavers!(rule::NoExit, market::MySocialMarketModel, t::Int64, leaving::BitVector)::Int64

    # no player leaves a closed market: clear the mark of every seat, and draw no random numbers -
    fill!(leaving, false)

    # return the number of players who leave -
    return 0
end

"""
    _leavers!(rule::ExitWhenEmpty, market::MySocialMarketModel, t::Int64, leaving::BitVector) -> Int64

Mark the seats whose players leave at the end of step `t` under the exit rule `ExitWhenEmpty()`. The
player in seat `i` leaves when it owns no share, `market.holdings[i] < 1`, or when its cash is below the
dealer's price, `market.cash[i] < P` with `P = dealerprice(market.dealer)`, and only when it entered
before step `t`, `market.born[i] < t`. The function `step!(...)` calls this helper after the dealer's
fills of step `t`, so the price `P` is the dealer's price after those fills. The rule covers social and
price-sensitive players alike. The function sets every entry of `leaving`, `true` for a player who leaves
and `false` for every other player, and draws no random numbers. This helper is private to the market
code.

### Arguments
- `rule::ExitWhenEmpty`: the exit rule.
- `market::MySocialMarketModel`: the market; the function does not change it.
- `t::Int64`: the step.
- `leaving::BitVector`: one entry per seat; the function sets every entry.

### Returns
- `Int64`: the number of players who leave.

### Example
```julia
# market comes from build(MySocialMarketModel, ...) with exitrule = ExitWhenEmpty()
leaving = falses(length(market.cash));
left = SocialGraphMarkets._leavers!(market.exitrule, market, 12, leaving);   # the players out of shares or short of cash
```
"""
function _leavers!(rule::ExitWhenEmpty, market::MySocialMarketModel, t::Int64, leaving::BitVector)::Int64

    # initialize -
    N = length(market.cash) # the number of seats
    price = dealerprice(market.dealer) # the dealer's price after the fills of step t
    left = 0 # the players who leave

    # go through the seats in seat order: a player who entered before step t leaves when it owns no share,
    # or when its cash is below the dealer's price -
    for i in 1:N
        leaving[i] = false
        if (market.born[i] < t)
            if (market.holdings[i] < 1 || market.cash[i] < price)
                leaving[i] = true
                left += 1
            end
        end
    end

    # return the number of players who leave -
    return left
end

"""
    _leavers!(rule::RandomTurnover, market::MySocialMarketModel, t::Int64, leaving::BitVector) -> Int64

Mark the seats whose players leave at the end of step `t` under the exit rule `RandomTurnover(chance)`.
The function goes through the seats in seat order and takes one uniform draw `u = rand(market.turnoverrng)`
for each seat, whatever player the seat holds. The player in seat `i` leaves when `u < rule.chance`, which
happens with the chance `rule.chance`, whatever its cash and its shares. The check takes `N` draws from the
turnover stream `market.turnoverrng` in every step, where `N` is the number of seats, and no other part of
the market draws from that stream. The function `step!(...)` calls this helper after the dealer's fills of
step `t` and before any new player enters. The function sets every entry of `leaving`, `true` for a player
who leaves and `false` for every other player. This helper is private to the market code.

### Arguments
- `rule::RandomTurnover`: the exit rule, with the chance `rule.chance` that the player in a seat leaves.
- `market::MySocialMarketModel`: the market; the function changes the random stream `market.turnoverrng`.
- `t::Int64`: the step.
- `leaving::BitVector`: one entry per seat; the function sets every entry.

### Returns
- `Int64`: the number of players who leave.

### Example
```julia
# market comes from build(MySocialMarketModel, ...) with exitrule = RandomTurnover(0.01)
leaving = falses(length(market.cash));
left = SocialGraphMarkets._leavers!(market.exitrule, market, 12, leaving);   # about 1% of the seats
```
"""
function _leavers!(rule::RandomTurnover, market::MySocialMarketModel, t::Int64, leaving::BitVector)::Int64

    # initialize -
    N = length(market.cash) # the number of seats
    left = 0 # the players who leave

    # go through the seats in seat order: one draw from the turnover stream for each seat, and the player
    # leaves when the draw is below the chance of the rule -
    for i in 1:N
        u = rand(market.turnoverrng)
        if (u < rule.chance)
            leaving[i] = true
            left += 1
        else
            leaving[i] = false
        end
    end

    # return the number of players who leave -
    return left
end

"""
    _seattraits(market::MySocialMarketModel, i::Int64) -> NamedTuple

Return the four traits of the policy of the player in seat `i`: the mean signal, the signal slope, the
Hold share, and the resting signal. The mean signal of a base rule is the mean of its signals, the
signal slope of a base rule is the least-squares slope of its signals against the bin `b`, the Hold
share of a base rule is the share of its signals that are Hold, and the resting signal of a base rule
is its signal at bin `0`. Each trait of the policy is the mean, over the base rules in row `i` of
`market.rules`, of the trait that `ruletraits(rule, market.number_of_bins, market.maxstep)` returns for each
base rule, the same mean that `policytraits(...)` takes over the base rules of a policy. The function reads
the traits of each base rule from its rule number, which does not allocate. A price-sensitive player has
base rules too, which a step does not use, and the function returns their traits. The leaver log of
`step!(...)` and the record of `simulate(...)` both take the traits of a seat from this helper, which is
private to the market code.

### Arguments
- `market::MySocialMarketModel`: the market; the function does not change it.
- `i::Int64`: the seat, from `1` to the number of seats.

### Returns
- `NamedTuple`: the fields `meansignal`, the mean signal; `slope`, the signal slope; `holdshare`, the Hold
  share; and `rest`, the resting signal; each a `Float64`.

### Example
```julia
# market comes from build(MySocialMarketModel, ...)
traits = SocialGraphMarkets._seattraits(market, 7);
traits.meansignal   # the mean signal of the policy of the player in seat 7
```
"""
function _seattraits(market::MySocialMarketModel, i::Int64)::NamedTuple

    # initialize -
    number = size(market.rules, 2) # the number of base rules, one for each middle color
    meansignal = 0.0 # the sum of the mean signals of the base rules
    slope = 0.0 # the sum of the signal slopes of the base rules
    holdshare = 0.0 # the sum of the Hold shares of the base rules
    rest = 0.0 # the sum of the resting signals of the base rules

    # add up the traits of the base rules in row i, each read from its rule number -
    for c in 1:number
        traits = ruletraits(market.rules[i, c], market.number_of_bins, market.maxstep)
        meansignal += traits.meansignal
        slope += traits.slope
        holdshare += traits.holdshare
        rest += traits.rest
    end

    # divide by the number of base rules, to get the means -
    return (meansignal = meansignal / number, slope = slope / number, holdshare = holdshare / number, rest = rest / number)
end

"""
    _leaverlog() -> NamedTuple

Return an empty leaver log: a NamedTuple of ten empty column vectors, one per column of the leavers table,
each with a fixed element type. The columns are `step`, `seat`, and `age` (`Vector{Int64}`);
`pricesensitive` (`Vector{Bool}`); `meansignal`, `slope`, `holdshare`, `rest`, and `cash`
(`Vector{Float64}`); and `holdings` (`Vector{Int64}`). The columns `meansignal`, `slope`, `holdshare`, and
`rest` hold the four traits of the policy of each player who leaves, the fields of `_seattraits(...)`: the
mean signal, the signal slope, the Hold share, and the resting signal. The function `step!(...)` adds one
entry to each column for each player who leaves (`_logleaver!(...)`), and `simulate(...)` turns the log into
the leavers table without a copy. This helper is private to the market code.

### Arguments
- None.

### Returns
- `NamedTuple`: the fields `step`, `seat`, `age`, `pricesensitive`, `meansignal`, `slope`, `holdshare`,
  `rest`, `cash`, and `holdings`, each an empty vector.

### Example
```julia
# market comes from build(MySocialMarketModel, ...) with exitrule = ExitWhenEmpty()
leaverlog = SocialGraphMarkets._leaverlog();
step!(market, 1; leaverlog = leaverlog);
length(leaverlog.seat)   # the number of players who left in step 1
```
"""
function _leaverlog()::NamedTuple

    # one empty vector per column, each with the element type of its column -
    return (step = Int64[], seat = Int64[], age = Int64[], pricesensitive = Bool[], meansignal = Float64[],
        slope = Float64[], holdshare = Float64[], rest = Float64[], cash = Float64[], holdings = Int64[])
end

"""
    _logleaver!(leaverlog::NamedTuple, market::MySocialMarketModel, i::Int64, t::Int64) -> Nothing

Add the player who leaves seat `i` at the end of step `t` to the leaver log `leaverlog`, one entry in each
of its ten columns. The function reads the player before the new player enters the seat: its step of
leaving `t`, its seat `i`, its age `t - market.born[i]`, whether it is price-sensitive, the four traits of
its policy from `_seattraits(market, i)` (the mean signal, the signal slope, the Hold share, and the resting
signal, each the mean over the base rules of the policy), and the cash and the shares that it takes out of
the market.
This helper is private to the market code; `step!(...)` calls it for each player who leaves, when a log is
given.

### Arguments
- `leaverlog::NamedTuple`: the leaver log, the ten columns that `_leaverlog()` returns; the function adds
  one entry to each column.
- `market::MySocialMarketModel`: the market; the function does not change it.
- `i::Int64`: the seat of the player who leaves.
- `t::Int64`: the step at whose end the player leaves.

### Returns
- `nothing`.

### Example
```julia
# market comes from build(MySocialMarketModel, ...)
leaverlog = SocialGraphMarkets._leaverlog();
SocialGraphMarkets._logleaver!(leaverlog, market, 7, 120);   # the player in seat 7, as it leaves at step 120
```
"""
function _logleaver!(leaverlog::NamedTuple, market::MySocialMarketModel, i::Int64, t::Int64)::Nothing

    # the four traits of the policy of the player in seat i -
    traits = _seattraits(market, i)

    # one entry in each column, in the order of the columns -
    push!(leaverlog.step, t)
    push!(leaverlog.seat, i)
    push!(leaverlog.age, t - market.born[i])
    push!(leaverlog.pricesensitive, market.pricesensitive[i])
    push!(leaverlog.meansignal, traits.meansignal)
    push!(leaverlog.slope, traits.slope)
    push!(leaverlog.holdshare, traits.holdshare)
    push!(leaverlog.rest, traits.rest)
    push!(leaverlog.cash, market.cash[i])
    push!(leaverlog.holdings, market.holdings[i])

    # return nothing: the function changes the log in place -
    return nothing
end

"""
    _countcolors!(colorcount::Vector{Int64}, market::MySocialMarketModel) -> Nothing

Count the social players of the market at each color, with one pass over the seats in seat order, and write
the counts into `colorcount`. A social player is the player in a seat with
`market.pricesensitive[i] == false`. With the colors running from `-K`, the Sell end, to `K`, the Buy end,
and `K = div(market.number_of_colors - 1, 2)`, entry `s + K + 1` of `colorcount` gets the number of social
players at color `s`. A social player intends to buy exactly when it is at the Buy end, and to sell exactly
when it is at the Sell end, so the last entry and the first entry of `colorcount` are also the numbers of
social players who intend to buy and to sell. The function `step!(...)` calls this helper after it stores
the intentions of the step in `market.lastorders` and the shown colors of the step in `market.lastcolors`,
and before it marks the players who leave, so that the counts describe the players who held the seats
during the step. The function does not allocate. This helper is private to the market code.

### Arguments
- `colorcount::Vector{Int64}`: the counts, one entry per color; the function overwrites every entry.
- `market::MySocialMarketModel`: the market; the function does not change it.

### Returns
- `nothing`.

### Throws
- `ArgumentError`: the buffer `colorcount` does not have `market.number_of_colors` entries.

### Example
```julia
# market comes from build(MySocialMarketModel, ...) with 5 colors
colorcount = zeros(Int64, 5);
SocialGraphMarkets._countcolors!(colorcount, market);
colorcount[1]   # the number of social players at the Sell end, color -2
```
"""
function _countcolors!(colorcount::Vector{Int64}, market::MySocialMarketModel)::Nothing

    # check that the buffer has one entry for each color -
    if (length(colorcount) != market.number_of_colors)
        throw(ArgumentError("colorcount needs $(market.number_of_colors) entries, one for each color, but it has $(length(colorcount))"))
    end

    # initialize: clear every entry of the buffer -
    K = div(market.number_of_colors - 1, 2) # the colors run from -K to K
    fill!(colorcount, 0)

    # go through the seats in seat order: entry s + K + 1 counts the social players at color s -
    for i in eachindex(market.colors)
        if (market.pricesensitive[i] == false)
            colorcount[market.colors[i] + K + 1] += 1
        end
    end

    # return nothing: the function changes colorcount in place -
    return nothing
end

"""
    step!(market::MySocialMarketModel, t::Int64; panic::Union{Nothing, BitVector} = nothing,
        leaverlog::Union{Nothing, NamedTuple} = nothing,
        colorcount::Union{Nothing, Vector{Int64}} = nothing) -> NamedTuple

Run step `t` of the market. A step has eight parts, in this order:

1. Each social player forms its new color and its intention from the traders that its seat follows: from
   their last intentions in `market.lastorders` under `ReadIntentions()`, or from their last colors in
   `market.lastcolors` under `ReadColors()` (`_updatesocial!(...)`).
2. Each price-sensitive player forms its intention from the dealer's price (`_updatepricesensitive!(...)`).
3. Under the fill rules `LimitPriceFill(tolerance)` and `ChanceFill(chance)`, each Buy order in the buy queue
   whose player is in the panic group is canceled (`_cancelpanicbuys!(...)`). Then each Buy or Sell intention
   that its player can back with cash or a share becomes an order at the back of the buy queue or the sell
   queue, with the seats visited in a random order, except that under those two fill rules a player whose
   order waits places no new order (`_placeorders!(...)`).
4. The orders that have waited `market.patience` steps or more are canceled (`_cancelorders!(...)`). Under
   the fill rule `ChanceFill(chance)`, each order left in the two queues then takes one draw from the fill
   stream `market.fillrng` that says whether it can trade in this step (`_drawfills!(...)`).
5. The Buy orders and the Sell orders that can trade under the fill rule `market.fill` trade with each
   other at the dealer's price, in their order of arrival, and the other orders keep their places
   (`_matchorders!(...)`). Under `FillAtAnyPrice()`, the orders at the fronts of the two queues trade.
6. The dealer fills up to `market.dealer.limit` of the orders that are left and can trade under the fill
   rule at the dealer's price for one share, and the dealer's price moves (`_dealerfill!(...)`).
7. The intentions of this step become `market.lastorders`, and the shown colors of this step become
   `market.lastcolors`: the color of a social player and `K` times the intention of a price-sensitive
   player, with `K = div(market.number_of_colors - 1, 2)`. The players read one of the two in the next step,
   as `market.reading` says, except at the seats of the players who leave in part 8. When a buffer
   `colorcount` is given, the function fills it with the number of social players at each color
   (`_countcolors!(...)`). The count comes before any player leaves, so it describes the players who held
   the seats during the step, including a player who sells its last share in the step and then leaves.
8. Leaving and entering. The exit rule `market.exitrule` marks the players who leave at the end of step `t`
   (`_leavers!(...)`): under `NoExit()`, no player; under `ExitWhenEmpty()`, each player who entered before
   step `t` and owns no share or has cash below the dealer's price after the fills of step `t`; under
   `RandomTurnover(chance)`, the player in each seat with the chance `chance`. Then the function goes
   through the players who leave in seat order: it adds an entry for the player in seat `i` to each column
   of `leaverlog` (`_logleaver!(...)`), when a log is given, and then puts a new player in seat `i` with
   `_enter!(market, i, t)`, which sets `market.lastorders[i]` and `market.lastcolors[i]` to `0` and
   `market.waiting[i]` to `false`. Last, the orders of the players who left are removed from the two queues
   (`_dropseatorders!(...)`).

The player in each seat of the panic group, a seat with `panic[i] == true`, intends to sell in this step,
social or price-sensitive. Under the fill rule `FillAtAnyPrice()`, every social player at an end of the
ladder returns to color `0` in the next step. Under `LimitPriceFill(tolerance)` and `ChanceFill(chance)`, a
player has at most one order in the two queues, and a social player whose order waits stays at its end of the
ladder until the order fills, is rejected, or is canceled, except that a social player of the panic group
moves to the Sell end in step `t` (the four rules of `AbstractFillRule`). Each order that leaves a queue, and
each new player, sets the entry `market.waiting[i]` of its seat to `false`. A player who leaves takes its cash
and its shares out of the market, and a new player brings the starting cash and the starting shares in, so the
total cash and the total shares of the players and the dealer stay fixed only in a closed market. A new player
starts with a Hold intention in `market.lastorders` and with the shown color `0` in `market.lastcolors`, and
the followers of its seat read one of the two in the next step. At its end, the function sets the step count
`market.steps` to `t`, so a later call of `simulate(...)` continues from step `t + 1`, even after a run that
stopped early or a loop of `step!(...)` calls written by hand.

The leaver log `leaverlog` is a NamedTuple of ten typed column vectors, which `_leaverlog()` returns empty.
For each player who leaves seat `i` at step `t`, the function adds one entry to each column, read before
the new player enters:
- `step`: the step `t`.
- `seat`: the seat `i`.
- `age`: the number of steps since the player entered, `t - market.born[i]`.
- `pricesensitive`: whether the player is price-sensitive.
- `meansignal`, `slope`, `holdshare`, and `rest`: the mean signal, the signal slope, the Hold share, and the
  resting signal of the policy of the player. The mean signal of a base rule is the mean of its
  signals, the signal slope of a base rule is the least-squares slope of its signals against the bin
  `b`, the Hold share of a base rule is the share of its signals that are Hold, and the resting signal
  of a base rule is its signal at bin `0`. Each trait of the policy is the mean, over the base rules in row
  `i` of `market.rules`, of the trait that `ruletraits(...)` returns, as `_seattraits(market, i)` computes
  it. A price-sensitive player has base rules too, which a step does not use.
- `cash` and `holdings`: the cash and the shares that the player takes out of the market.

### Arguments
- `market::MySocialMarketModel`: the market; the step changes it, and sets `market.steps` to `t`.
- `t::Int64`: the number of this step. Each new order and each new player records it.
- `panic::Union{Nothing, BitVector}`: the panic group (keyword argument), one entry per seat, `true` for a
  player who is forced to sell in this step. The default `nothing` means no panic.
- `leaverlog::Union{Nothing, NamedTuple}`: the log of the players who leave (keyword argument), the ten
  columns that `_leaverlog()` returns; the function adds one entry to each column for each player who
  leaves. The default `nothing` means no log and no extra work.
- `colorcount::Union{Nothing, Vector{Int64}}`: a buffer with one entry per color (keyword argument), which
  the function overwrites with the number of social players at each color during the step: entry
  `s + K + 1` counts the social players at color `s`, with `K = div(market.number_of_colors - 1, 2)`. The
  default `nothing` means no count and no extra work. The buffer does not change the returned NamedTuple.

### Returns
- `NamedTuple`: the fields
    - `price`: the dealer's price after the fills of this step.
    - `buys` and `sells`: the number of new Buy orders and the number of new Sell orders.
    - `matched`: the number of pairs of orders that traded with each other.
    - `dealer`: the dealer's net sale, the shares the dealer sold minus the shares it bought; negative when
      the dealer bought more shares than it sold.
    - `filled`: the number of orders the dealer filled.
    - `canceled`: the number of orders canceled, for waiting `market.patience` steps or more, because a
      player's own Buy and Sell orders met, because the player who placed them left, or, under
      `LimitPriceFill(tolerance)` and `ChanceFill(chance)`, because a player of the panic group lost its Buy
      order.
    - `rejected`: the number of intentions and orders that the players could not back with cash or a share,
      at placing, at matching, and at the dealer's fills.
    - `buyqueue` and `sellqueue`: the number of orders still waiting in each queue at the end of the step.
      Under `LimitPriceFill(tolerance)` and `ChanceFill(chance)`, a player has at most one order in the two
      queues, so the two numbers count the players whose orders wait.
    - `left`: the number of players who left at the end of the step.

### Throws
- `ArgumentError`: a buffer `colorcount` is given that does not have `market.number_of_colors` entries.
  The function checks the buffer first, so the market is unchanged when it throws.
- `ArgumentError`: the base rule that a social player at a middle color uses has a rule number outside `0` to
  `market.powers[end] - 1`, or, when a log `leaverlog` is given, a base rule of a player who leaves has such a
  rule number, for example a rule number written into `market.rules` for another number of bins or another
  largest step. The function reads each rule number only when the step uses it, so the market can be partly
  changed when the function throws.

### Example
```julia
# market comes from build(MySocialMarketModel, ...) with exitrule = ExitWhenEmpty() and 5 colors
leavers = SocialGraphMarkets._leaverlog();   # ten empty columns for the players who leave
colorcount = zeros(Int64, 5);   # the social players at each color during the step
result = step!(market, 1; leaverlog = leavers, colorcount = colorcount);
result.price   # the dealer's price after step 1
```
"""
function step!(market::MySocialMarketModel, t::Int64; panic::Union{Nothing, BitVector} = nothing,
    leaverlog::Union{Nothing, NamedTuple} = nothing, colorcount::Union{Nothing, Vector{Int64}} = nothing)::NamedTuple

    # check the buffer of the color counts before the step changes the market -
    if (colorcount !== nothing)
        if (length(colorcount) != market.number_of_colors)
            throw(ArgumentError("colorcount needs $(market.number_of_colors) entries, one for each color, but it has $(length(colorcount))"))
        end
    end

    # initialize -
    N = length(market.cash) # the number of seats
    K = div(market.number_of_colors - 1, 2) # the colors run from -K to K
    orders = zeros(Int64, N) # the intention of each player in this step: 1 Buy, 0 Hold, -1 Sell
    leaving = falses(N) # true for each seat whose player leaves at the end of this step

    # 1. each social player forms its new color and its intention from the shown values of the last step -
    _updatesocial!(market, orders, panic)

    # 2. each price-sensitive player forms its intention from the dealer's price -
    _updatepricesensitive!(market, orders, panic)

    # 3. under a fill rule that ties a player to its order, each player of the panic group loses its waiting Buy order -
    forced = 0 # the Buy orders of the panic group that are canceled
    if (panic !== nothing)
        if (_tiesplayer(market.fill) == true)
            forced = _cancelpanicbuys!(market, panic)
        end
    end

    # then the intentions that the players can back become orders at the backs of the two queues -
    placed = _placeorders!(market, orders, t)

    # 4. cancel the orders that have waited patience steps or more, and then, under ChanceFill(chance), take the draw
    # of each order that is left -
    expired = _cancelorders!(market, t)
    _drawfills!(market)

    # 5. the Buy orders and the Sell orders that can trade at the dealer's price trade with each other -
    matches = _matchorders!(market)

    # 6. the dealer fills the orders that are left and can trade, and its price moves -
    fills = _dealerfill!(market)
    price = dealerprice(market.dealer) # the price after the fills; leaving and entering do not change it

    # 7. the intentions and the shown colors of this step are what the players read in the next step; part 8
    # sets the seat of each player who leaves to 0 -
    market.lastorders = orders
    lastcolors = zeros(Int64, N) # the shown color of each seat
    for i in 1:N
        if (market.pricesensitive[i] == true)
            lastcolors[i] = K * orders[i] # a price-sensitive player shows K times its intention
        else
            lastcolors[i] = market.colors[i] # a social player shows its color
        end
    end
    market.lastcolors = lastcolors

    # when a buffer is given, count the social players at each color, before any player leaves -
    if (colorcount !== nothing)
        _countcolors!(colorcount, market)
    end

    # 8. leaving and entering: the exit rule of the market marks every player who leaves -
    left = _leavers!(market.exitrule, market, t, leaving)
    dropped = 0 # the orders of the players who leave
    if (left > 0)

        # in seat order, log each player who leaves, and put a new player in its seat -
        for i in 1:N
            if (leaving[i] == true)

                # log the player who leaves, before the new player enters: one entry in each column of the log -
                if (leaverlog !== nothing)
                    _logleaver!(leaverlog, market, i, t)
                end

                # a new player takes seat i, with the starting cash and the starting shares -
                _enter!(market, i, t)
            end
        end

        # remove the orders of the players who left, with one pass over each queue -
        dropped += _dropseatorders!(market.buyqueue, leaving)
        dropped += _dropseatorders!(market.sellqueue, leaving)
    end

    # the market has now run step t -
    market.steps = t

    # return what happened in this step -
    return (price = price, buys = placed.buys, sells = placed.sells, matched = matches.matched, dealer = fills.net,
        filled = fills.filled, canceled = forced + expired + matches.canceled + dropped,
        rejected = placed.rejected + matches.rejected + fills.rejected,
        buyqueue = length(market.buyqueue), sellqueue = length(market.sellqueue), left = left)
end
