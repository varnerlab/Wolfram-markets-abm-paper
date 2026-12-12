# ------------------------------------------------------------------------------------------------ #
# Factory.jl
#
# The `build(...)` methods. Each method takes a model type and a NamedTuple of settings, checks the
# settings, and returns a filled model.
#
#   build(MyTraderPolicyModel, data)   the policy of a trader, with its table of next colors
#   build(MyEntryMixModel, data)       the entry mix, with its table of chances
#   build(MySocialGraphModel, data)    the social graph: follow lists and attention weights
#   build(MyDealerModel, data)         the constant-product dealer, with its fill limit
#   build(MySocialMarketModel, data)   the market, with a new player in each seat
#
# Private helper:
#
#   _percolor(value, colors)           one setting for each middle color, from one number or a Dict
# ------------------------------------------------------------------------------------------------ #

"""
    build(modeltype::Type{MyTraderPolicyModel}, data::NamedTuple) -> MyTraderPolicyModel

Build the policy of a trader from a base rule for each middle color, and fill the table of next
colors with the ladder. The colors run from `-K` to `K`, with `K = div(colors - 1, 2)`. A signal is a
whole number from `-D` to `D`, where `D` is the largest step, the setting `maxstep`: a positive signal is
a Buy signal, a negative signal is a Sell signal, and the signal `0` is the Hold signal. A trader with a
middle color `s` moves to the color `clamp(s + signal, -K, K)`, that is, by the signal, except that a step
that would pass an end of the ladder stops at that end. The bins run from `-B` to `B`, with
`B = div(bins - 1, 2)`. The signal for bin `b` is the digit of the rule number `rules[s]` in base `2D + 1`
at the power `b + B`, minus `D`. A trader at the Buy end `K` or the Sell end `-K` returns to color `0`, and
the table holds `0` for both ends. In a market with the fill rule `LimitPriceFill(tolerance)` or
`ChanceFill(chance)`, a trader whose order waits in a queue stays at its end instead, unless a forced
panic moves it to the Sell end (`AbstractFillRule`).

### Arguments
- `modeltype::Type{MyTraderPolicyModel}`: the type of model to build.
- `data::NamedTuple`: the settings, with the fields
    - `colors::Int64`: the number of colors, an odd number at least `3`.
    - `bins::Int64`: the number of bins, an odd number at least `3`, with `(2 ⋅ maxstep + 1)^bins` at most
      `2^63 - 1`: at most `39` bins for `maxstep = 1` and `27` bins for `maxstep = 2`.
    - `maxstep::Int64`: the largest step `D`, a whole number from `1` to `colors - 2`, which is `2K - 1`,
      the distance from the lowest middle color `-K + 1` to the Buy end `K`.
    - `rules::Dict{Int64, Int64}`: middle color `s` => the rule number of its base rule, from `0` to
      `(2 ⋅ maxstep + 1)^bins - 1`, for every middle color `-K + 1` to `K - 1` and no other color.

### Returns
- `MyTraderPolicyModel`: a policy with its `colors`, `bins`, `maxstep`, `rules`, and `table` set.

### Throws
- `ArgumentError`: `colors` is even or less than `3`, `maxstep` is outside `1` to `colors - 2`, `bins` is
  even or less than `3`, `(2 ⋅ maxstep + 1)^bins` does not fit in an `Int64`, `rules` does not have exactly
  the middle colors as its keys, or a rule number is outside `0` to `(2 ⋅ maxstep + 1)^bins - 1`.

### Example
```julia
policy = build(MyTraderPolicyModel, (colors = 5, bins = 9, maxstep = 1, rules = Dict(-1 => 6426, 0 => 6426, 1 => 6426)));
```
"""
function build(modeltype::Type{MyTraderPolicyModel}, data::NamedTuple)::MyTraderPolicyModel

    # initialize -
    colors = data.colors # the number of colors
    bins = data.bins # the number of bins
    maxstep = data.maxstep # the largest step D
    rules = Dict{Int64, Int64}(data.rules) # middle color => the rule number of its base rule

    # check the number of colors: a Buy end, a Sell end, and a color 0 halfway between them -
    if (colors < 3 || iseven(colors))
        throw(ArgumentError("colors must be an odd number, at least 3"))
    end
    K = div(colors - 1, 2) # the colors run from -K, the Sell end, to K, the Buy end

    # check the largest step: from 1 to 2K - 1, the distance from the lowest middle color to the Buy end -
    if (maxstep < 1 || maxstep > colors - 2)
        throw(ArgumentError("maxstep must be from 1 to colors - 2 = $(colors - 2), but it is $(maxstep)"))
    end

    # check the number of bins: an odd number, so that the bins run from -B to B, and few enough that every rule
    # number fits in an Int64 -
    _checkbins(bins, maxstep)
    B = div(bins - 1, 2) # the bins run from -B to B

    # check that there is one base rule for each middle color, and none for the ends -
    if (sort(collect(keys(rules))) != collect((-K + 1):(K - 1)))
        throw(ArgumentError("rules needs one base rule for each middle color $(-K + 1) to $(K - 1), and no other color"))
    end

    # check that each rule number has one digit in base 2 * maxstep + 1 for each bin -
    base = 2 * maxstep + 1 # the base of the digits of a rule number
    for s in (-K + 1):(K - 1)
        if (rules[s] < 0 || rules[s] >= base^bins)
            throw(ArgumentError("the base rule of color $(s) must be between 0 and $(base)^$(bins) - 1"))
        end
    end

    # fill the table of next colors. Row s + K + 1 holds own color s, and column b + B + 1 holds bin b,
    # because Julia counts rows and columns from 1 -
    table = zeros(Int64, colors, bins) # one row per own color, one column per bin
    for s in (-K):K
        for b in (-B):B
            if (s == -K || s == K)
                # an end: back to color 0, unless an order of the trader waits in a queue of the market -
                table[s + K + 1, b + B + 1] = 0
            else
                # the color moves by the signal, except that a step that would pass an end stops at that end -
                table[s + K + 1, b + B + 1] = clamp(s + rulesignal(rules[s], b, bins, maxstep), -K, K)
            end
        end
    end

    # build and fill the model -
    model = MyTraderPolicyModel() # an empty policy
    model.colors = colors # the number of colors
    model.bins = bins # the number of bins
    model.maxstep = maxstep # the largest step
    model.rules = rules # the base rule of each middle color
    model.table = table # the next color from the policy and the ladder

    # return the populated model -
    return model
end

"""
    _percolor(value::Real, colors::Int64) -> Dict{Int64, Float64}

Turn one number into a setting for each middle color: every middle color `-K + 1` to `K - 1`, with
`K = div(colors - 1, 2)`, gets `value`, converted to a `Float64`. The number can be any real number,
for example `0` or `0.2`. This helper is private to `build(MyEntryMixModel, ...)`.

### Arguments
- `value::Real`: the number that every middle color uses.
- `colors::Int64`: the number of colors, an odd number at least `3`.

### Returns
- `Dict{Int64, Float64}`: middle color => `Float64(value)`.

### Example
```julia
SocialGraphMarkets._percolor(0.2, 5)   # Dict(-1 => 0.2, 0 => 0.2, 1 => 0.2)
```
"""
function _percolor(value::Real, colors::Int64)::Dict{Int64, Float64}

    # give every middle color the same number, as a Float64 -
    K = div(colors - 1, 2) # the colors run from -K to K
    result = Dict{Int64, Float64}()
    for s in (-K + 1):(K - 1)
        result[s] = Float64(value)
    end

    return result
end

"""
    _percolor(value::Dict{Int64, <:Real}, colors::Int64) -> Dict{Int64, Float64}

Check a setting for each middle color and return a copy of it, with each number converted to a
`Float64`. The keys of `value` must be exactly the middle colors `-K + 1` to `K - 1`, with
`K = div(colors - 1, 2)`. The values can be any real numbers: Julia types the `Dict` written as
`Dict(-1 => -0.2, 0 => 0, 1 => 0.2)` as a `Dict{Int64, Real}`, and the helper accepts it. This helper is
private to `build(MyEntryMixModel, ...)`.

### Arguments
- `value::Dict{Int64, <:Real}`: middle color => the number that color uses.
- `colors::Int64`: the number of colors, an odd number at least `3`.

### Returns
- `Dict{Int64, Float64}`: a copy of `value`, with `Float64` values.

### Throws
- `ArgumentError`: the keys of `value` are not exactly the middle colors.

### Example
```julia
SocialGraphMarkets._percolor(Dict(-1 => -0.2, 0 => 0, 1 => 0.2), 5)   # Dict(-1 => -0.2, 0 => 0.0, 1 => 0.2)
```
"""
function _percolor(value::Dict{Int64, <:Real}, colors::Int64)::Dict{Int64, Float64}

    # check that the keys are exactly the middle colors -
    K = div(colors - 1, 2) # the colors run from -K to K
    if (sort(collect(keys(value))) != collect((-K + 1):(K - 1)))
        throw(ArgumentError("a setting for each color needs one number for each middle color $(-K + 1) to $(K - 1), and no other color"))
    end

    # copy the numbers as Float64 values, so the mix does not share a Dict with the caller -
    result = Dict{Int64, Float64}()
    for s in (-K + 1):(K - 1)
        result[s] = Float64(value[s])
    end

    return result
end

"""
    build(modeltype::Type{MyEntryMixModel}, data::NamedTuple) -> MyEntryMixModel

Build the entry mix, the distribution from which a new trader draws its base rules. A signal is a
whole number `a` from `-D` to `D`, where `D` is the largest step, the setting `maxstep`. For middle
color `s` and bin `b`, with the bins running from `-B` to `B` and `B = div(bins - 1, 2)`, the chance
of signal `a` is `exp(h_s ⋅ (a / D) + J_s ⋅ (b / B) ⋅ (a / D) - μ_s ⋅ (|a| / D))` divided by the sum of
that expression over the `2D + 1` signals, where `h_s`, `J_s`, and `μ_s` are the lean, the conformity,
and the Hold preference of color `s`. With `h_s = J_s = μ_s = 0`, each signal has the chance
`1 / (2D + 1)` at every bin. The largest exponent is subtracted before `exp`, so that large settings
cannot overflow.

### Arguments
- `modeltype::Type{MyEntryMixModel}`: the type of model to build.
- `data::NamedTuple`: the settings, with the fields
    - `colors::Int64`: the number of colors, an odd number at least `3`.
    - `bins::Int64`: the number of bins, an odd number at least `3`, with `(2 ⋅ maxstep + 1)^bins` at most
      `2^63 - 1`: at most `39` bins for `maxstep = 1` and `27` bins for `maxstep = 2`.
    - `maxstep::Int64`: the largest step `D`, a whole number from `1` to `colors - 2`.
    - `lean`: the lean `h_s`, either one real number that every middle color uses, for example `0` or
      `0.2`, or a `Dict` with `Int64` keys and real values, with one number for each middle color.
      The builder stores every number as a `Float64`.
    - `conformity`: the conformity `J_s`, in the same two forms.
    - `hold`: the Hold preference `μ_s`, in the same two forms.
    - `pricesensitive::Float64`: the chance, from `0` to `1`, that a new trader is price-sensitive.

### Returns
- `MyEntryMixModel`: a mix with its `colors`, `bins`, `maxstep`, `lean`, `conformity`, `hold`,
  `pricesensitive`, and `chances` set.

### Throws
- `ArgumentError`: `colors` is even or less than `3`, `maxstep` is outside `1` to `colors - 2`, `bins` is
  even or less than `3`, `(2 ⋅ maxstep + 1)^bins` does not fit in an `Int64`, a `Dict` setting does not
  have exactly the middle colors as its keys, a lean, conformity, or Hold preference is not finite (`NaN`,
  `Inf`, or `-Inf`), or `pricesensitive` is not a number from `0` to `1` (for example `NaN` or `1.5`).

### Example
```julia
mix = build(MyEntryMixModel, (colors = 5, bins = 9, maxstep = 1, lean = Dict(-1 => -0.2, 0 => 0.0, 1 => 0.2),
    conformity = 0.0, hold = 0.0, pricesensitive = 0.0));
```
"""
function build(modeltype::Type{MyEntryMixModel}, data::NamedTuple)::MyEntryMixModel

    # initialize -
    colors = data.colors # the number of colors
    bins = data.bins # the number of bins
    maxstep = data.maxstep # the largest step D
    pricesensitive = Float64(data.pricesensitive) # the chance that a new trader is price-sensitive

    # check the number of colors, the largest step, the number of bins, and the chance -
    if (colors < 3 || iseven(colors))
        throw(ArgumentError("colors must be an odd number, at least 3"))
    end
    if (maxstep < 1 || maxstep > colors - 2) # from 1 to 2K - 1, the distance from the lowest middle color to the Buy end
        throw(ArgumentError("maxstep must be from 1 to colors - 2 = $(colors - 2), but it is $(maxstep)"))
    end
    _checkbins(bins, maxstep)
    if ((0.0 <= pricesensitive && pricesensitive <= 1.0) == false) # a chance from 0 to 1; NaN fails too
        throw(ArgumentError("pricesensitive must be between 0 and 1, but it is $(pricesensitive)"))
    end
    K = div(colors - 1, 2) # the colors run from -K to K
    B = div(bins - 1, 2) # the bins run from -B to B

    # turn each setting into one Float64 for each middle color -
    lean = _percolor(data.lean, colors)
    conformity = _percolor(data.conformity, colors)
    hold = _percolor(data.hold, colors)

    # check that every number is finite: NaN, Inf, or -Inf would make the chances NaN -
    for (name, setting) in (("lean", lean), ("conformity", conformity), ("hold", hold))
        for s in (-K + 1):(K - 1)
            if (isfinite(setting[s]) == false)
                throw(ArgumentError("$(name) must be a finite number, but the $(name) of middle color $(s) is $(setting[s])"))
            end
        end
    end

    # fill the chances: middle color s + K, bin b + B + 1, signal a + maxstep + 1 -
    chances = zeros(Float64, colors - 2, bins, 2 * maxstep + 1)
    exponents = zeros(Float64, 2 * maxstep + 1) # the exponent of each of the 2 * maxstep + 1 signals
    for s in (-K + 1):(K - 1)
        for b in (-B):B

            # the exponent of each signal a = -maxstep, ..., maxstep; each setting multiplies a / maxstep, which
            # runs from -1 to 1, or |a| / maxstep, which runs from 0 to 1 -
            for a in (-maxstep):maxstep
                exponents[a + maxstep + 1] = lean[s] * (a / maxstep) + conformity[s] * (b / B) * (a / maxstep) - hold[s] * (abs(a) / maxstep)
            end

            # subtract the largest exponent, so that exp cannot overflow -
            largest = maximum(exponents)
            total = 0.0
            for a in (-maxstep):maxstep
                chances[s + K, b + B + 1, a + maxstep + 1] = exp(exponents[a + maxstep + 1] - largest)
                total += chances[s + K, b + B + 1, a + maxstep + 1]
            end

            # divide by the sum, so that the chances of the 2 * maxstep + 1 signals add up to 1 -
            for a in (-maxstep):maxstep
                chances[s + K, b + B + 1, a + maxstep + 1] = chances[s + K, b + B + 1, a + maxstep + 1] / total
            end
        end
    end

    # build and fill the model -
    model = MyEntryMixModel() # an empty mix
    model.colors = colors # the number of colors
    model.bins = bins # the number of bins
    model.maxstep = maxstep # the largest step
    model.lean = lean # the lean of each middle color
    model.conformity = conformity # the conformity of each middle color
    model.hold = hold # the Hold preference of each middle color
    model.pricesensitive = pricesensitive # the chance of a price-sensitive trader
    model.chances = chances # the chance of each signal

    # return the populated model -
    return model
end

"""
    build(modeltype::Type{MySocialGraphModel}, data::NamedTuple) -> MySocialGraphModel

Build the social graph of the market. The `kind` setting chooses whom each trader follows:
- `GridSocialGraph()`: a square grid that wraps around at its edges; each trader follows its 4 nearest
  neighbors.
- `RandomSocialGraph()`: each trader follows a Poisson number of traders (at least one), with mean
  `mean_followed`, chosen at random.
- `PreferentialSocialGraph()`: traders join in a random order, and each follows a Poisson number of the
  traders who joined before it (at least one). It picks a trader with a chance proportional to
  `1 +` that trader's followers so far. The first trader to join follows no one.
- `SmallWorldSocialGraph()`: the traders sit on a ring, and each follows its `mean_followed` nearest
  traders. Each link then moves to a random trader with the chance `rewire`.

After the links, each attention weight is drawn uniformly between the two numbers of the `attention`
setting, in the order of the `followed` lists. The follow lists and the attention weights all come from
the seeded generator `Xoshiro(seed)`, so the same settings give the same graph. The time to build the
graph grows in proportion to its number of links.

### Arguments
- `modeltype::Type{MySocialGraphModel}`: the type of model to build.
- `data::NamedTuple`: the settings, with the fields
    - `kind::AbstractSocialGraphKind`: the kind of graph.
    - `number_of_traders::Int64`: the number of traders. A grid needs a square number, at least `9`.
    - `mean_followed`: the number of traders a trader follows (not used by the grid). On the random and
      the preferential-attachment graphs, `mean_followed` is a real number from `1` to the smaller of
      `number_of_traders - 1` and `700`, the mean of the Poisson draw before each draw is kept between `1`
      and the number of traders available. On the small-world graph, every trader follows exactly
      `mean_followed` traders, a whole number from `1` to `number_of_traders - 1`.
    - `attention::Tuple{Float64, Float64}`: the lowest and highest attention weight, from `0` to `1`.
    - `rewire::Float64`: the chance that a small-world link moves (used only by the small-world graph).
    - `seed::Int64`: the seed of the random number generator.

### Returns
- `MySocialGraphModel`: a graph with its `kind`, `followed`, and `attention` set.

### Throws
- `ArgumentError`: the attention range does not satisfy `0 ≤ lowest ≤ highest ≤ 1` (for example
  `(NaN, 1.0)`), or a kind rejects its settings (for example, a grid whose number of traders is not a
  square, a `mean_followed` outside its range, or a small-world `rewire` that is not a number from `0`
  to `1`).

### Example
```julia
graph = build(MySocialGraphModel, (kind = PreferentialSocialGraph(), number_of_traders = 65536,
    mean_followed = 4, attention = (0.5, 1.0), rewire = 0.1, seed = 1));
```
"""
function build(modeltype::Type{MySocialGraphModel}, data::NamedTuple)::MySocialGraphModel

    # initialize -
    kind = data.kind # the kind of graph
    N = data.number_of_traders # the number of traders
    (lowest, highest) = data.attention # the range of the attention weights
    rng = Xoshiro(data.seed) # a seeded random number generator, so the same seed gives the same graph

    # check the attention range: a weight is a chance; NaN, Inf, and -Inf fail too -
    if ((0.0 <= lowest && lowest <= highest && highest <= 1.0) == false)
        throw(ArgumentError("the attention range must satisfy 0 ≤ lowest ≤ highest ≤ 1, but attention is $(data.attention)"))
    end

    # whom each trader follows; Julia picks the _followlists method from the type of kind (Graphs.jl) -
    followed = _followlists(kind, data, rng)

    # one attention weight for each link, drawn uniformly between lowest and highest -
    attention = Vector{Vector{Float64}}(undef, N) # trader i => its attention weights
    for i in 1:N
        weights = zeros(Float64, length(followed[i])) # one weight for each trader that i follows
        for k in eachindex(weights)
            weights[k] = lowest + (highest - lowest) * rand(rng) # rand(rng) is uniform between 0 and 1
        end
        attention[i] = weights
    end

    # build and fill the model -
    model = MySocialGraphModel() # an empty graph
    model.kind = kind # the kind of graph
    model.followed = followed # whom each trader follows
    model.attention = attention # the attention weight of each followed trader

    # return the populated model -
    return model
end

"""
    build(modeltype::Type{MyDealerModel}, data::NamedTuple) -> MyDealerModel

Build the constant-product dealer of the market. The dealer starts with `depth` shares per trader, and
with the cash that makes its price equal to `price`. The most orders the dealer fills in one step is
`limit_per_trader ⋅ number_of_traders`, rounded to the nearest whole number and at least `1`, so that the
limit grows with the number of traders.

### Arguments
- `modeltype::Type{MyDealerModel}`: the type of model to build.
- `data::NamedTuple`: the settings, with the fields
    - `price::Float64`: the starting price `P₀`, a finite number greater than `0`.
    - `depth::Float64`: the shares per trader `d`, a finite number greater than `0`, so the dealer starts
      with `Q₀ = d ⋅ number_of_traders` shares.
    - `number_of_traders::Int64`: the number of traders in the market.
    - `limit_per_trader::Float64`: the most orders the dealer fills in one step, per trader, a finite number
      `0` or more.

### Returns
- `MyDealerModel`: a dealer with `shares = depth ⋅ number_of_traders`, `cash = price ⋅ shares`,
  `limit = max(1, round(Int64, limit_per_trader ⋅ number_of_traders))`, and the number of traders
  `number_of_traders`, which the market builder checks against the number of seats of the market.

### Throws
- `ArgumentError`: `price` or `depth` is not a positive, finite number (for example `NaN` or `Inf`),
  `depth ⋅ number_of_traders` is less than `1`, or `limit_per_trader` is not a finite number `0` or more.

### Example
```julia
dealer = build(MyDealerModel, (price = 100.0, depth = 5.0, number_of_traders = 225, limit_per_trader = 10 / 225));
dealer.limit   # 10
```
"""
function build(modeltype::Type{MyDealerModel}, data::NamedTuple)::MyDealerModel

    # initialize -
    price = Float64(data.price) # the starting price P₀
    depth = Float64(data.depth) # the shares per trader d
    N = data.number_of_traders # the number of traders
    shares = depth * N # the starting shares Q₀ = d ⋅ N
    cash = price * shares # the starting cash W₀ = P₀ ⋅ Q₀

    # check the price and the depth: a positive, finite price, and at least one share; NaN, Inf, and -Inf fail -
    if ((0.0 < price && price < Inf) == false)
        throw(ArgumentError("price must be a positive, finite number, but it is $(price)"))
    end
    if ((0.0 < depth && depth < Inf && 1.0 <= shares) == false)
        throw(ArgumentError("depth must be a positive, finite number, and depth ⋅ number_of_traders must be at least 1, but depth is $(depth)"))
    end

    # check the fill limit per trader: a negative limit has no meaning; NaN, Inf, and -Inf fail too -
    if ((0.0 <= data.limit_per_trader && data.limit_per_trader < Inf) == false)
        throw(ArgumentError("limit_per_trader must be a finite number, zero or positive, but it is $(data.limit_per_trader)"))
    end

    # the most orders filled in one step: the limit per trader times the number of traders, at least one -
    limit = max(1, round(Int64, data.limit_per_trader * N))

    # build and fill the model -
    model = MyDealerModel() # an empty dealer
    model.cash = cash # the cash W
    model.shares = shares # the shares Q
    model.limit = limit # the most orders filled in one step
    model.number_of_traders = N # the number of traders the dealer was built for

    # return the populated model -
    return model
end

"""
    build(modeltype::Type{MySocialMarketModel}, data::NamedTuple) -> MySocialMarketModel

Build the market from its social graph, its dealer, and its entry mix, with one seat for each trader of
the graph. Both queues start empty. The builder creates a master generator `Xoshiro(seed)` and takes seven
numbers from it, each with `rand(master, UInt64)`, in this order: the seeds of the random streams
`attentionrng`, `newsrng`, `pricerng`, and `orderrng`, the entry seed `entryseed`, the seed of the random
stream `turnoverrng`, and the seed of the fill stream `fillrng`. The entry stream `entryrng` needs no seed of
its own, because `_enter!(...)` reseeds it from the entry seed, the seat, and the step before every entry.
The graph was built from its own seed, and the market builder does not change the graph. The builder stores
the powers of `2 ⋅ maxstep + 1` that `_rulepowers(bins, maxstep)` returns in the field `powers`, so that a
step reads the signal of a base rule without computing a power. The builder then puts a new player in each
seat, in seat order, at step `0`.
Each new player draws whether it is price-sensitive and its base rules from the entry mix, and its
averaging window and its band width from the ranges `windows` and `bands`. Each new player starts at color
`0` with a Hold intention, the starting cash and shares, and no order in a queue. The moving average `P̄` of
the price of each new player starts at the dealer's price `P`, and the spread `σ`, the average distance of
the price from `P̄`, starts at `0.01 ⋅ P`.

### Arguments
- `modeltype::Type{MySocialMarketModel}`: the type of model to build.
- `data::NamedTuple`: the settings, with the fields
    - `graph::MySocialGraphModel`: the social graph.
    - `dealer::MyDealerModel`: the dealer, built for as many traders as the graph has seats. The market
      keeps its own copy of the dealer and changes only that copy, so two markets built from one dealer do
      not share it, and the dealer itself does not change.
    - `entrymix::MyEntryMixModel`: the entry mix, with the same number of colors, the same number of bins,
      and the same largest step as the market.
    - `colors::Int64`: the number of colors, an odd number at least `3`.
    - `bins::Int64`: the number of bins, an odd number at least `3`, with `(2 ⋅ maxstep + 1)^bins` at most
      `2^63 - 1`: at most `39` bins for `maxstep = 1` and `27` bins for `maxstep = 2`.
    - `maxstep::Int64`: the largest step `D`, a whole number from `1` to `colors - 2`: a signal of a base
      rule is a whole number from `-D` to `D`.
    - `news::Float64`: the chance of a random move of one color, from `0` to `1`.
    - `patience::Int64`: the steps an order waits before it is canceled, at least `1`.
    - `activity::Float64`: the chance that a price-sensitive player acts in a step, from `0` to `1`.
    - `windows::Tuple{Float64, Float64}`: the shortest and the longest averaging window, in steps, with
      `1 ≤ shortest ≤ longest < Inf`.
    - `bands::Tuple{Float64, Float64}`: the narrowest and the widest band width `β`, with
      `0 ≤ narrowest ≤ widest < Inf`.
    - `cash::Float64`: the starting cash of each player, a finite number `0` or more.
    - `holdings::Int64`: the starting shares of each player, `0` or more.
    - `exitrule::AbstractExitRule`: the exit rule, `NoExit()` for a closed market, or `ExitWhenEmpty()` or
      `RandomTurnover(chance)` for an open market.
    - `rounding::AbstractBinRounding`: the bin rounding, `RoundHalfTowardZero()`, `RoundHalfDown()`, or
      `RoundHalfAwayFromZero()`.
    - `reading::AbstractReading`: the reading, `ReadIntentions()` for a market in which a social player reads
      the intentions of the traders it follows, or `ReadColors()` for a market in which it reads their colors.
    - `fill::AbstractFillRule`: the fill rule, `FillAtAnyPrice()` for a market in which every order can trade
      at any price, `LimitPriceFill(tolerance)` for a market in which each order carries a limit price, with a
      tolerance `0` or more (`Inf` is allowed), or `ChanceFill(chance)` for a market in which each order in a
      queue can trade with the chance `chance`, a number from `0` to `1`, in each step.
    - `seed::Int64`: the seed of the master generator.

### Returns
- `MySocialMarketModel`: a market with a player in every seat, two empty queues, and `steps = 0`.

### Throws
- `ArgumentError`: `colors` is even or less than `3`, `maxstep` is outside `1` to `colors - 2`, `bins` is
  even or less than `3`, `(2 ⋅ maxstep + 1)^bins` does not fit in an `Int64`, the entry mix has a different
  number of colors, a different number of bins, or a different largest step, `news`, `activity`, or the
  chance of a `RandomTurnover` exit rule is not a number from `0` to `1`
  (for example `NaN` or `1.5`), the dealer was built for a number of traders other than the number of
  seats, `patience` is not a finite number at least `1`, `windows` does not satisfy
  `1 ≤ shortest ≤ longest < Inf`, `bands` does not satisfy `0 ≤ narrowest ≤ widest < Inf`, `cash` or
  `holdings` is not a finite number `0` or more, the tolerance of a `LimitPriceFill` fill rule is negative or
  `NaN`, or the chance of a `ChanceFill` fill rule is not a number from `0` to `1`. The check of each number
  setting also rejects `NaN`.

### Example
```julia
graph = build(MySocialGraphModel, (kind = PreferentialSocialGraph(), number_of_traders = 1024,
    mean_followed = 4, attention = (0.5, 1.0), rewire = 0.1, seed = 1));
dealer = build(MyDealerModel, (price = 100.0, depth = 5.0, number_of_traders = 1024,
    limit_per_trader = 10 / 225));
mix = build(MyEntryMixModel, (colors = 5, bins = 9, maxstep = 1, lean = 0.0, conformity = 0.0, hold = 0.0,
    pricesensitive = 20 / 225));
market = build(MySocialMarketModel, (graph = graph, dealer = dealer, entrymix = mix, colors = 5, bins = 9,
    maxstep = 1, news = 0.01, patience = 5, activity = 0.1, windows = (10.0, 40.0), bands = (1.0, 2.0),
    cash = 1000.0, holdings = 10, exitrule = NoExit(), rounding = RoundHalfTowardZero(),
    reading = ReadIntentions(), fill = FillAtAnyPrice(), seed = 1)); # a closed market in which every order can trade at any price
```
"""
function build(modeltype::Type{MySocialMarketModel}, data::NamedTuple)::MySocialMarketModel

    # initialize -
    graph = data.graph # the social graph
    N = length(graph.followed) # the number of seats, one for each trader of the graph
    colors = data.colors # the number of colors
    bins = data.bins # the number of bins
    maxstep = data.maxstep # the largest step D
    exitrule = data.exitrule # how players leave
    fillrule = data.fill # when an order can trade

    # check the number of colors: a Buy end, a Sell end, and a color 0 halfway between them -
    if (colors < 3 || iseven(colors))
        throw(ArgumentError("colors must be an odd number, at least 3"))
    end

    # check the largest step: from 1 to 2K - 1, the distance from the lowest middle color to the Buy end -
    if (maxstep < 1 || maxstep > colors - 2)
        throw(ArgumentError("maxstep must be from 1 to colors - 2 = $(colors - 2), but it is $(maxstep)"))
    end

    # check the number of bins: an odd number, so that the bins run from -B to B, and few enough that every rule
    # number fits in an Int64 -
    _checkbins(bins, maxstep)

    # check that the entry mix draws base rules for the middle colors, the bins, and the largest step of this market -
    if (data.entrymix.colors != colors)
        throw(ArgumentError("the entry mix has $(data.entrymix.colors) colors, but the market has $(colors)"))
    end
    if (data.entrymix.bins != bins)
        throw(ArgumentError("the entry mix has $(data.entrymix.bins) bins, but the market has $(bins)"))
    end
    if (data.entrymix.maxstep != maxstep)
        throw(ArgumentError("the entry mix has the largest step $(data.entrymix.maxstep), but the market has the largest step $(maxstep)"))
    end

    # check the chances: news, activity, and the chance of random turnover; NaN fails the first two checks too -
    if ((0.0 <= data.news && data.news <= 1.0) == false)
        throw(ArgumentError("news must be between 0 and 1, but it is $(data.news)"))
    end
    if ((0.0 <= data.activity && data.activity <= 1.0) == false)
        throw(ArgumentError("activity must be between 0 and 1, but it is $(data.activity)"))
    end
    if (exitrule isa RandomTurnover)
        if ((0.0 <= exitrule.chance && exitrule.chance <= 1.0) == false) # NaN fails too
            throw(ArgumentError("the chance of RandomTurnover must be between 0 and 1, but it is $(exitrule.chance)"))
        end
    end

    # check the fill rule: a tolerance of 0 or more, with Inf allowed, and a chance from 0 to 1; NaN fails both checks -
    if (fillrule isa LimitPriceFill)
        if ((fillrule.tolerance >= 0.0) == false)
            throw(ArgumentError("the tolerance of LimitPriceFill must be 0 or more, but it is $(fillrule.tolerance)"))
        end
    end
    if (fillrule isa ChanceFill)
        if ((0.0 <= fillrule.chance && fillrule.chance <= 1.0) == false)
            throw(ArgumentError("the chance of ChanceFill must be between 0 and 1, but it is $(fillrule.chance)"))
        end
    end

    # check that the dealer was built for one trader in each seat of this market -
    if (data.dealer.number_of_traders != N)
        throw(ArgumentError("the dealer was built for $(data.dealer.number_of_traders) traders, but the graph has $(N) seats"))
    end

    # check the patience, the windows, the bands, and the budget of a new player -
    if ((1 <= data.patience && data.patience < Inf) == false) # an order waits at least one step; NaN and Inf fail too
        throw(ArgumentError("patience must be at least 1, but it is $(data.patience)"))
    end
    if ((1.0 <= data.windows[1] && data.windows[1] <= data.windows[2] && data.windows[2] < Inf) == false) # a window is at least one step; NaN and Inf fail too
        throw(ArgumentError("windows must satisfy 1 ≤ shortest ≤ longest < Inf, but windows is $(data.windows)"))
    end
    if ((0.0 <= data.bands[1] && data.bands[1] <= data.bands[2] && data.bands[2] < Inf) == false) # a band width is not negative; NaN and Inf fail too
        throw(ArgumentError("bands must satisfy 0 ≤ narrowest ≤ widest < Inf, but bands is $(data.bands)"))
    end
    if ((0.0 <= data.cash && data.cash < Inf) == false) # a player cannot start in debt; NaN and Inf fail too
        throw(ArgumentError("cash must be a finite number, zero or positive, but it is $(data.cash)"))
    end
    if ((0 <= data.holdings && data.holdings < Inf) == false) # a player cannot start short of shares; NaN and Inf fail too
        throw(ArgumentError("holdings must be zero or positive, but it is $(data.holdings)"))
    end

    # one random stream per mechanism, each seeded from a master generator, so the same seed gives the same run -
    master = Xoshiro(data.seed) # the master generator
    attentionrng = Xoshiro(rand(master, UInt64)) # whether a trader looks at each trader it follows
    newsrng = Xoshiro(rand(master, UInt64)) # the news
    pricerng = Xoshiro(rand(master, UInt64)) # whether a price-sensitive player acts
    orderrng = Xoshiro(rand(master, UInt64)) # the shuffle of the new orders
    entryseed = rand(master, UInt64) # the entry seed; _enter! reseeds the entry stream from it before each entry
    turnoverrng = Xoshiro(rand(master, UInt64)) # the draws of the exit rule RandomTurnover
    fillrng = Xoshiro(rand(master, UInt64)) # the draws of the fill rule ChanceFill, the seventh number of the master
    entryrng = Xoshiro(0) # the entry stream; its starting state is never used, because _enter! reseeds it first

    # the market's own copy of the dealer, so that two markets built from one dealer do not share it -
    dealer = MyDealerModel() # an empty dealer
    dealer.cash = data.dealer.cash # the cash W
    dealer.shares = data.dealer.shares # the shares Q
    dealer.limit = data.dealer.limit # the most orders filled in one step
    dealer.number_of_traders = data.dealer.number_of_traders # the number of traders the dealer was built for

    # build and fill the model; the per-seat entries are placeholders until a player enters each seat -
    model = MySocialMarketModel() # an empty market
    model.graph = graph # the social graph
    model.dealer = dealer # the market's own copy of the dealer
    model.number_of_colors = colors # the number of colors
    model.number_of_bins = bins # the number of bins
    model.maxstep = maxstep # the largest step
    model.powers = _rulepowers(bins, maxstep) # the powers of 2 * maxstep + 1, the weights of the digits of a rule number
    model.reading = data.reading # what a social player reads from the traders it follows
    model.rules = zeros(Int64, N, colors - 2) # one row per seat, one column per middle color
    model.pricesensitive = fill(false, N) # whether the player in each seat is price-sensitive
    model.colors = zeros(Int64, N) # the color of each player
    model.lastorders = zeros(Int64, N) # last step's intention of each player
    model.lastcolors = zeros(Int64, N) # last step's shown color of each player
    model.cash = zeros(Float64, N) # each player's cash
    model.holdings = zeros(Int64, N) # the shares each player owns
    model.born = zeros(Int64, N) # the step at which each player entered
    model.buyqueue = MyQueue{MyOrderModel}() # an empty buy queue
    model.sellqueue = MyQueue{MyOrderModel}() # an empty sell queue
    model.waiting = fill(false, N) # no seat has an order in a queue
    model.mayfill = fill(false, N) # no draw of the fill stream yet
    model.news = data.news # the chance of a random move
    model.patience = data.patience # steps before an order is canceled
    model.activity = data.activity # the chance a price-sensitive player acts
    model.windows = (Float64(data.windows[1]), Float64(data.windows[2])) # the range of the windows
    model.bands = (Float64(data.bands[1]), Float64(data.bands[2])) # the range of the band widths
    model.window = zeros(Float64, N) # averaging window of each player
    model.band = zeros(Float64, N) # band width of each player
    model.average = zeros(Float64, N) # average price of each player
    model.spread = zeros(Float64, N) # average distance of the price from the average
    model.entrymix = data.entrymix # the distribution from which a new player draws
    model.exitrule = exitrule # how players leave
    model.rounding = data.rounding # how the bin rounds a half
    model.fill = fillrule # when an order can trade
    model.startcash = Float64(data.cash) # a new player's cash
    model.startholdings = data.holdings # a new player's shares
    model.steps = 0 # no steps yet
    model.attentionrng = attentionrng # the random stream of attention
    model.newsrng = newsrng # the random stream of the news
    model.pricerng = pricerng # the random stream of the price-sensitive players
    model.orderrng = orderrng # the random stream of the order shuffle
    model.entryseed = entryseed # the entry seed
    model.entryrng = entryrng # the random stream of the new players
    model.turnoverrng = turnoverrng # the random stream of random turnover
    model.fillrng = fillrng # the random stream of the fill rule ChanceFill

    # put a new player in each seat, in seat order, at step 0 (_enter! is in Market.jl) -
    for i in 1:N
        _enter!(model, i, 0)
    end

    # return the populated model -
    return model
end
