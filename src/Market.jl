# ------------------------------------------------------------------------------------------------ #
# Market.jl
#
# The market of traders on a social graph: the price of the dealer, and the entry of a new player
# into a seat. The market has one seat for each trader of the social graph, and the player in a
# seat is the trader who trades from it.
#
# Public functions:
#
#   dealerprice(dealer)        the price of the dealer, its cash divided by its shares
#
# Private helpers:
#
#   _enter!(market, i, t)      puts a new player in seat i at step t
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
