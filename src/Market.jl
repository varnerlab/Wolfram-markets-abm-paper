# ------------------------------------------------------------------------------------------------ #
# Market.jl
#
# The market of traders on a social graph: the price of the dealer, the entry of a new player into
# a seat, and the intentions that the players form in a step. The market has one seat for each
# trader of the social graph, and the player in a seat is the trader who trades from it. An
# intention uses the one code of the package: Buy = 1, Hold = 0, Sell = -1.
#
# Public functions:
#
#   dealerprice(dealer)                             the price of the dealer, its cash divided by its shares
#   neighborhoodbin(total, followed, rounding)      the bin, from -4 to 4, of a social player
#
# Private helpers:
#
#   _enter!(market, i, t)                           puts a new player in seat i at step t
#   _updatesocial!(market, orders, panic)           the new color and intention of each social player
#   _updatepricesensitive!(market, orders, panic)   the new intention of each price-sensitive player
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
and draws the rest of its settings from the random stream `market.entryrng`, in a fixed order:

1. One uniform draw `u`: the player is price-sensitive when `u < market.entrymix.pricesensitive`, and
   social otherwise.
2. One base rule for each middle color `s`, in increasing order from `-K + 1` to `K - 1`, where
   `K = div(market.number_of_colors - 1, 2)`, each drawn with
   `drawrule(market.entryrng, market.entrymix, s)`.
3. One uniform draw for the averaging window, scaled into the range `market.windows`.
4. One uniform draw for the band width, scaled into the range `market.bands`.

Draws 2 to 4 happen for every player, price-sensitive or social, so that every entry uses the same number
of random numbers. A step uses the base rules only of a social player, and the window and the band width
only of a price-sensitive player. The new player starts with the cash `market.startcash`, the shares
`market.startholdings`, color `0`, and a Hold intention (`0`). The entry `market.born[i]` records the step
`t`. The moving average `market.average[i]` of the price starts at the dealer's price `P`, and the spread
`market.spread[i]`, the average distance of the price from the moving average, starts at `0.01 ⋅ P`. The
function does not change the two queues. This helper is private to the market code; the market builder
`build(MySocialMarketModel, ...)` calls it for every seat at step `0`.

### Arguments
- `market::MySocialMarketModel`: the market; the function changes the entries of seat `i`.
- `i::Int64`: the seat, from `1` to the number of seats.
- `t::Int64`: the step at which the player enters, `0` for the players who start the market.

### Returns
- `nothing`.

### Example
```julia
# market comes from build(MySocialMarketModel, ...)
SocialGraphMarkets._enter!(market, 7, 120);   # a new player takes seat 7 at step 120
```
"""
function _enter!(market::MySocialMarketModel, i::Int64, t::Int64)::Nothing

    # initialize -
    K = div(market.number_of_colors - 1, 2) # the colors run from -K to K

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
    market.born[i] = t

    # the moving average starts at the dealer's price, and the spread at 1% of that price -
    price = dealerprice(market.dealer)
    market.average[i] = price
    market.spread[i] = 0.01 * price

    # return nothing: the function changes the market in place -
    return nothing
end

"""
    neighborhoodbin(total::Int64, followed::Int64, rounding::RoundHalfTowardZero) -> Int64

Return the bin of a social player, a player who reads the traders it follows, as a whole number from `-4`
to `4`, with halves rounded toward bin `0`. In a step, the player looks at each trader it follows with the
chance of an attention weight, and adds up the last intentions, Buy (`1`), Hold (`0`), or Sell (`-1`), of
the traders it looks at. The sum `total` then runs from `-followed` to `followed`, where `followed` is the
number of traders the player follows. The bin is the value `4 ⋅ total / followed` rounded to the nearest
whole number. A value exactly halfway between two whole numbers goes toward `0`: `1.5` becomes bin `1`,
and `-1.5` becomes bin `-1`. The function uses whole-number arithmetic only. A player who follows no one
has bin `0`, and for a player who follows 4 traders, the bin is the sum `total` itself.

### Arguments
- `total::Int64`: the sum of the last intentions that the player sees, from `-followed` to `followed`.
- `followed::Int64`: the number of traders the player follows, `0` or more.
- `rounding::RoundHalfTowardZero`: the bin rounding, `RoundHalfTowardZero()`.

### Returns
- `Int64`: the bin, from `-4` to `4`.

### Throws
- `ArgumentError`: `followed` is negative, or `total` is outside `-followed` to `followed`.

### Example
```julia
neighborhoodbin(3, 8, RoundHalfTowardZero())    # 1: the value 1.5 goes toward 0
neighborhoodbin(-3, 8, RoundHalfTowardZero())   # -1: the value -1.5 goes toward 0
```
"""
function neighborhoodbin(total::Int64, followed::Int64, rounding::RoundHalfTowardZero)::Int64

    # check the arguments: a player sees at most one intention from each trader it follows -
    if (followed < 0 || abs(total) > followed)
        throw(ArgumentError("total must be between -followed and followed, but total is $(total) and followed is $(followed)"))
    end

    # a player who follows no one has bin 0 -
    if (followed == 0)
        return 0
    end

    # round x = 4 ⋅ total / followed with a half toward 0. For x ≥ 0 the bin is ceil(x - 1/2), and for x < 0
    # the bin is floor(x + 1/2). cld(a, b) and fld(a, b) are the ceiling and the floor of a / b, in whole numbers -
    if (total >= 0)
        return cld(8 * total - followed, 2 * followed)
    else
        return fld(8 * total + followed, 2 * followed)
    end
end

"""
    neighborhoodbin(total::Int64, followed::Int64, rounding::RoundHalfDown) -> Int64

Return the bin of a social player, a player who reads the traders it follows, as a whole number from `-4`
to `4`, with halves rounded down, toward Sell. In a step, the player looks at each trader it follows with
the chance of an attention weight, and adds up the last intentions, Buy (`1`), Hold (`0`), or Sell (`-1`),
of the traders it looks at. The sum `total` then runs from `-followed` to `followed`, where `followed` is
the number of traders the player follows. The bin is the value `4 ⋅ total / followed` rounded to the
nearest whole number. A value exactly halfway between two whole numbers goes down: `1.5` becomes bin `1`,
and `-1.5` becomes bin `-2`. The bin is `cld(8 ⋅ total - followed, 2 ⋅ followed)`, the ceiling of
`4 ⋅ total / followed - 1/2`, computed in whole numbers. A player who follows no one has bin `0`, and for
a player who follows 4 traders, the bin is the sum `total` itself.

### Arguments
- `total::Int64`: the sum of the last intentions that the player sees, from `-followed` to `followed`.
- `followed::Int64`: the number of traders the player follows, `0` or more.
- `rounding::RoundHalfDown`: the bin rounding, `RoundHalfDown()`.

### Returns
- `Int64`: the bin, from `-4` to `4`.

### Throws
- `ArgumentError`: `followed` is negative, or `total` is outside `-followed` to `followed`.

### Example
```julia
neighborhoodbin(3, 8, RoundHalfDown())    # 1: the value 1.5 goes down
neighborhoodbin(-3, 8, RoundHalfDown())   # -2: the value -1.5 goes down, toward Sell
```
"""
function neighborhoodbin(total::Int64, followed::Int64, rounding::RoundHalfDown)::Int64

    # check the arguments: a player sees at most one intention from each trader it follows -
    if (followed < 0 || abs(total) > followed)
        throw(ArgumentError("total must be between -followed and followed, but total is $(total) and followed is $(followed)"))
    end

    # a player who follows no one has bin 0 -
    if (followed == 0)
        return 0
    end

    # round x = 4 ⋅ total / followed with a half down: the bin is ceil(x - 1/2) = cld(8 ⋅ total - followed, 2 ⋅ followed).
    # cld(a, b) is the ceiling of a / b, in whole numbers -
    return cld(8 * total - followed, 2 * followed)
end

"""
    _updatesocial!(market::MySocialMarketModel, orders::Vector{Int64}, panic::Union{Nothing, BitVector}) -> Nothing

Form the new color and the new intention of each social player in a step of the market. A social player
is a player who is not price-sensitive, the player in a seat with `market.pricesensitive[i] == false`.
The update is synchronous: every player reads `market.lastorders`, the intentions of the last step, and
the function never changes `market.lastorders`. The function goes through the seats in seat order. For
the player in seat `i`, with the colors running from `-K` to `K` and
`K = div(market.number_of_colors - 1, 2)`:

1. Attention: for each trader in the follow list `market.graph.followed[i]`, in the order of the list,
   one draw `rand(market.attentionrng)`. When the draw is below the attention weight of that trader,
   the player looks at that trader and adds the last intention of that trader to the sum `total`.
2. The bin: `neighborhoodbin(total, length(market.graph.followed[i]), market.rounding)`.
3. The ladder: a player at the Sell end `-K` or the Buy end `K` returns to color `0`. A player at a
   middle color `s`, from `-K + 1` to `K - 1`, moves by the signal `rulesignal(market.rules[i, s + K], bin)`
   of the base rule of that player for color `s`.
4. News: one draw `u = rand(market.newsrng)`. With `ν = market.news`, the chance of news, the color moves
   one step up when `u < ν / 2` and one step down when `ν / 2 ≤ u < ν`, and is then kept inside `-K` to
   `K`. News also moves a player who returns to color `0` from an end.
5. Panic: a player in the panic group, the seats with `panic[i] == true`, moves to the Sell end `-K`.
6. The function stores the color in `market.colors[i]` and writes the intention into `orders[i]`: Buy
   (`1`) at color `K`, Sell (`-1`) at color `-K`, and Hold (`0`) at every other color.

Every seat takes its attention draws and its news draw, whatever player it holds, so that a run and its
control use the same random numbers wherever the two runs agree. The player in a price-sensitive seat
discards these draws, and the function leaves the color of that player and the entry of that seat in
`orders` unchanged. This helper is private to the market code.

### Arguments
- `market::MySocialMarketModel`: the market; the function changes `market.colors` and the two random
  streams `market.attentionrng` and `market.newsrng`.
- `orders::Vector{Int64}`: the intentions of this step, one entry per seat; the function writes the
  entries of the social players.
- `panic::Union{Nothing, BitVector}`: the panic group, one entry per seat, `true` for a player who is
  forced to sell in this step, or `nothing` for no panic.

### Returns
- `nothing`.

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
    news = market.news # the chance of news

    # go through the seats in seat order -
    for i in 1:N

        # 1. attention: one draw for each trader that seat i follows, in the order of the follow list. When the
        # draw is below the attention weight of a followed trader, the last intention of that trader joins the sum -
        followed = graph.followed[i] # the traders that seat i follows
        weights = graph.attention[i] # the attention weight of each trader that seat i follows
        total = 0 # the sum of the last intentions that the player sees
        for k in eachindex(followed)
            if (rand(market.attentionrng) < weights[k])
                total += market.lastorders[followed[k]]
            end
        end

        # news: one draw for each seat, social or price-sensitive, so that a run and its control share the stream -
        u = rand(market.newsrng)

        # a price-sensitive player discards its draws, and keeps its color and its entry in orders -
        if (market.pricesensitive[i] == false)

            # 2. the bin, from the sum and the number of traders that seat i follows -
            bin = neighborhoodbin(total, length(followed), market.rounding)

            # 3. the ladder: an end color returns to 0, and a middle color s moves by the signal of its base rule -
            s = market.colors[i] # the color of the player in seat i at the start of the step
            color = 0 # the new color
            if (s == -K || s == K)
                color = 0
            else
                color = s + rulesignal(market.rules[i, s + K], bin) # column s + K holds the base rule of color s
            end

            # 4. news: one step up when u < news / 2, one step down when news / 2 ≤ u < news, kept between -K and K -
            if (u < news / 2)
                color = color + 1
            elseif (u < news)
                color = color - 1
            end
            color = clamp(color, -K, K)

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
2. The player updates its moving average `μ = market.average[i]` of the price to `μ + (P - μ) / w`, and
   then its spread `σ = market.spread[i]`, the average distance of the price from `μ`, to
   `σ + (|P - μ| - σ) / w` with the new `μ`.
3. The player acts when `u < market.activity`, which happens with the chance `market.activity`. A player
   who acts intends to buy (`1`) when the price is below the band, `P < μ - β ⋅ σ`, and to sell (`-1`)
   when the price is above the band, `P > μ + β ⋅ σ`. A player who does not act, or who sees the price
   inside the band, intends to hold (`0`).
4. A player in the panic group, the seats with `panic[i] == true`, intends to sell (`-1`).
5. The function writes the intention into `orders[i]`.

Every seat takes its activity draw, whatever player it holds, so that a run and its control use the same
random numbers wherever the two runs agree. The player in a social seat discards the draw, and the
function leaves its entry in `orders` unchanged. The function never changes `market.lastorders`. This
helper is private to the market code.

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

            # 2. update the average μ, then the spread σ with the new μ, each a moving average over about window[i] steps -
            market.average[i] = market.average[i] + (price - market.average[i]) / market.window[i]
            market.spread[i] = market.spread[i] + (abs(price - market.average[i]) - market.spread[i]) / market.window[i]

            # 3. with the chance activity, act when the price leaves the band μ ± β ⋅ σ; otherwise hold -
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
