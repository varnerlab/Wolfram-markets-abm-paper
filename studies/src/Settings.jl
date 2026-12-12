# ------------------------------------------------------------------------------------------------ #
# Settings.jl
#
# The baseline settings of the studies, and the functions that turn a table of settings into a
# market. The baseline settings are the settings of the quick start of `README.md` with 256 x 256
# traders in place of 64 x 64, and the turnover chance 0.001 that only the exit rule "turnover"
# uses. The settings come from the market of the CHEME 5800 L16a lecture. A study changes some
# fields of the baseline settings with `merge(...)` and builds the market with `buildmarket(...)`.
# This file is included by `studies/Include.jl`.
#
# Functions:
#
#   baselinesettings()                 the NamedTuple of the baseline settings
#   graphkind(name)                    the kind of social graph with the given name
#   exitrule(name, chance)             the exit rule with the given name
#   binrounding(name)                  the bin rounding with the given name
#   readingrule(name)                  the reading with the given name
#   fillrule(name, tolerance, chance)  the fill rule with the given name
#   buildentrymix(settings)            builds the entry mix from the settings
#   buildmarket(settings)              builds the market from the settings
#   withreplicate(settings, r)         the settings of replicate r, with graph seed r and market seed r
# ------------------------------------------------------------------------------------------------ #

"""
    baselinesettings() -> NamedTuple

Return the baseline settings of the studies: the settings of the quick start of `README.md` with 256 x 256 traders in
place of 64 x 64, and the turnover chance 0.001 that only the exit rule `"turnover"` uses. The settings come from the
market of the CHEME 5800 L16a lecture.

### Arguments
- None.

### Returns
- `NamedTuple`: the fields `side`, the number of traders along one side of the square of traders; `kind`, the name
  of the kind of social graph; `mean_followed`, `attention`, `rewire`, and `graphseed`, the settings of the social
  graph; `price`, `depth`, and `limit_per_trader`, the settings of the dealer; `colors`, `bins`, `maxstep`, `lean`,
  `conformity`, `hold`, and `pricesensitive`, the settings of the entry mix; `news`, `patience`, `activity`,
  `windows`, `bands`, `cash`, and `holdings`, the settings of the market; `exit`, the name of the exit rule;
  `turnover`, the exit chance used only by the exit rule `"turnover"`; `rounding`, the name of the bin rounding;
  `reading`, the name of the reading, `"intention"` or `"color"`; `fill`, the name of the fill rule, `"any"`,
  `"limit"`, or `"chance"`; `tolerance`, the tolerance used only by the fill rule `"limit"`; `fillchance`, the chance
  of a fill used only by the fill rule `"chance"`; and `seed`, the seed of the market. The field `maxstep` is the
  largest step, the largest number of colors that a base rule moves a social trader in one step.

### Example
```julia
settings = baselinesettings();
settings.side   # 256
```
"""
function baselinesettings()::NamedTuple

    # the settings of the quick start of README.md at 256 x 256 traders, and the turnover chance -
    return (side = 256, kind = "preferential", mean_followed = 4, attention = (0.5, 1.0), rewire = 0.1, graphseed = 1,
        price = 100.0, depth = 5.0, limit_per_trader = 10 / 225,
        colors = 5, bins = 9, maxstep = 1, lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 20 / 225,
        news = 0.01, patience = 5, activity = 0.1, windows = (10.0, 40.0), bands = (1.0, 2.0),
        cash = 1000.0, holdings = 10, exit = "empty", turnover = 0.001, rounding = "zero", reading = "intention",
        fill = "any", tolerance = 0.0, fillchance = 1.0, seed = 1)
end

"""
    graphkind(name::String) -> AbstractSocialGraphKind

Return the kind of social graph with the given name.

### Arguments
- `name::String`: the name of the kind, `"grid"`, `"random"`, `"preferential"`, or `"smallworld"`.

### Returns
- `AbstractSocialGraphKind`: the kind of social graph, `GridSocialGraph()`, `RandomSocialGraph()`, `PreferentialSocialGraph()`, or `SmallWorldSocialGraph()`.

### Example
```julia
graphkind("grid")   # GridSocialGraph()
```

### Throws
- `ArgumentError`: when `name` is not one of the four names; the message lists the allowed names.
"""
function graphkind(name::String)::AbstractSocialGraphKind

    # return the kind that has this name -
    if (name == "grid")
        return GridSocialGraph()
    elseif (name == "random")
        return RandomSocialGraph()
    elseif (name == "preferential")
        return PreferentialSocialGraph()
    elseif (name == "smallworld")
        return SmallWorldSocialGraph()
    end

    # the name is not one of the four names -
    throw(ArgumentError("unknown kind of social graph \"$(name)\"; the allowed names are \"grid\", \"random\", \"preferential\", and \"smallworld\""))
end

"""
    exitrule(name::String, chance::Float64) -> AbstractExitRule

Return the exit rule with the given name.

### Arguments
- `name::String`: the name of the exit rule, `"closed"`, `"empty"`, or `"turnover"`.
- `chance::Float64`: the chance that a player leaves in a step; the exit rule `"turnover"` uses it, and the other two exit rules ignore it.

### Returns
- `AbstractExitRule`: the exit rule, `NoExit()`, `ExitWhenEmpty()`, or `RandomTurnover(chance)`.

### Example
```julia
exitrule("turnover", 0.001)   # RandomTurnover(0.001)
```

### Throws
- `ArgumentError`: when `name` is not one of the three names; the message lists the allowed names.
"""
function exitrule(name::String, chance::Float64)::AbstractExitRule

    # return the exit rule that has this name -
    if (name == "closed")
        return NoExit()
    elseif (name == "empty")
        return ExitWhenEmpty()
    elseif (name == "turnover")
        return RandomTurnover(chance)
    end

    # the name is not one of the three names -
    throw(ArgumentError("unknown exit rule \"$(name)\"; the allowed names are \"closed\", \"empty\", and \"turnover\""))
end

"""
    binrounding(name::String) -> AbstractBinRounding

Return the bin rounding with the given name.

### Arguments
- `name::String`: the name of the bin rounding, `"zero"`, `"down"`, or `"away"`.

### Returns
- `AbstractBinRounding`: the bin rounding, `RoundHalfTowardZero()` for `"zero"`, `RoundHalfDown()` for `"down"`, or `RoundHalfAwayFromZero()` for `"away"`.

### Example
```julia
binrounding("zero")   # RoundHalfTowardZero()
```

### Throws
- `ArgumentError`: when `name` is not one of the three names; the message lists the allowed names.
"""
function binrounding(name::String)::AbstractBinRounding

    # return the bin rounding that has this name -
    if (name == "zero")
        return RoundHalfTowardZero()
    elseif (name == "down")
        return RoundHalfDown()
    elseif (name == "away")
        return RoundHalfAwayFromZero()
    end

    # the name is not one of the three names -
    throw(ArgumentError("unknown bin rounding \"$(name)\"; the allowed names are \"zero\", \"down\", and \"away\""))
end

"""
    readingrule(name::String) -> AbstractReading

Return the reading with the given name: what a social trader reads from the traders that it follows.

### Arguments
- `name::String`: the name of the reading, `"intention"` or `"color"`.

### Returns
- `AbstractReading`: the reading, `ReadIntentions()` for `"intention"` or `ReadColors()` for `"color"`.

### Example
```julia
readingrule("color")   # ReadColors()
```

### Throws
- `ArgumentError`: when `name` is not one of the two names; the message lists the allowed names.
"""
function readingrule(name::String)::AbstractReading

    # return the reading that has this name -
    if (name == "intention")
        return ReadIntentions()
    elseif (name == "color")
        return ReadColors()
    end

    # the name is not one of the two names -
    throw(ArgumentError("unknown reading \"$(name)\"; the allowed names are \"intention\" and \"color\""))
end

"""
    fillrule(name::String, tolerance::Float64, chance::Float64) -> AbstractFillRule

Return the fill rule with the given name: the rule that says when an order in a queue of the market can trade.

### Arguments
- `name::String`: the name of the fill rule, `"any"`, `"limit"`, or `"chance"`.
- `tolerance::Float64`: the tolerance of the limit price, `0` or more; the fill rule `"limit"` uses it, and the other two fill
  rules ignore it.
- `chance::Float64`: the chance, from `0` to `1`, that an order in a queue can trade in a step; the fill rule `"chance"` uses
  it, and the other two fill rules ignore it.

### Returns
- `AbstractFillRule`: the fill rule, `FillAtAnyPrice()` for `"any"`, `LimitPriceFill(tolerance)` for `"limit"`, or
  `ChanceFill(chance)` for `"chance"`.

### Example
```julia
fillrule("limit", 0.002, 1.0)   # LimitPriceFill(0.002)
```

### Throws
- `ArgumentError`: when `name` is not one of the three names; the message lists the allowed names.
"""
function fillrule(name::String, tolerance::Float64, chance::Float64)::AbstractFillRule

    # return the fill rule that has this name -
    if (name == "any")
        return FillAtAnyPrice()
    elseif (name == "limit")
        return LimitPriceFill(tolerance)
    elseif (name == "chance")
        return ChanceFill(chance)
    end

    # the name is not one of the three names -
    throw(ArgumentError("unknown fill rule \"$(name)\"; the allowed names are \"any\", \"limit\", and \"chance\""))
end

"""
    buildentrymix(settings::NamedTuple) -> MyEntryMixModel

Build the entry mix, the distribution from which every new player draws its policy, from the settings.

### Arguments
- `settings::NamedTuple`: the settings, with the fields `colors`, `bins`, `maxstep`, `lean`, `conformity`, `hold`, and `pricesensitive`.

### Returns
- `MyEntryMixModel`: the entry mix.

### Example
```julia
mix = buildentrymix(baselinesettings());
```
"""
function buildentrymix(settings::NamedTuple)::MyEntryMixModel

    # build the entry mix from the settings of the entry mix, including the largest step maxstep -
    return build(MyEntryMixModel, (colors = settings.colors, bins = settings.bins, maxstep = settings.maxstep, lean = settings.lean, conformity = settings.conformity,
        hold = settings.hold, pricesensitive = settings.pricesensitive))
end

"""
    buildmarket(settings::NamedTuple) -> MySocialMarketModel

Build the market from the settings: the social graph of `side^2` traders with seed `graphseed`, the dealer,
the entry mix, and the market with seed `seed`.

### Arguments
- `settings::NamedTuple`: the settings, with every field of `baselinesettings()`.

### Returns
- `MySocialMarketModel`: the market.

### Example
```julia
settings = merge(baselinesettings(), (side = 16,));
market = buildmarket(settings);
```
"""
function buildmarket(settings::NamedTuple)::MySocialMarketModel

    # the number of traders is the square of the side -
    number_of_traders = settings.side^2

    # the social graph -
    graph = build(MySocialGraphModel, (kind = graphkind(settings.kind), number_of_traders = number_of_traders,
        mean_followed = settings.mean_followed, attention = settings.attention, rewire = settings.rewire, seed = settings.graphseed))

    # the dealer, with a limit per trader that scales with the number of traders -
    dealer = build(MyDealerModel, (price = settings.price, depth = settings.depth, number_of_traders = number_of_traders,
        limit_per_trader = settings.limit_per_trader))

    # the entry mix -
    mix = buildentrymix(settings)

    # the market -
    return build(MySocialMarketModel, (graph = graph, dealer = dealer, entrymix = mix, colors = settings.colors, bins = settings.bins,
        maxstep = settings.maxstep, news = settings.news, patience = settings.patience, activity = settings.activity, windows = settings.windows,
        bands = settings.bands, cash = settings.cash, holdings = settings.holdings,
        exitrule = exitrule(settings.exit, settings.turnover), rounding = binrounding(settings.rounding),
        reading = readingrule(settings.reading), fill = fillrule(settings.fill, settings.tolerance, settings.fillchance),
        seed = settings.seed))
end

"""
    withreplicate(settings::NamedTuple, r::Int64) -> NamedTuple

Return the settings of replicate `r`: the settings with `graphseed = r` and `seed = r`.

### Arguments
- `settings::NamedTuple`: the settings.
- `r::Int64`: the number of the replicate.

### Returns
- `NamedTuple`: the settings with the fields `graphseed` and `seed` set to `r`.

### Example
```julia
settings = withreplicate(baselinesettings(), 3);
settings.seed   # 3
```
"""
function withreplicate(settings::NamedTuple, r::Int64)::NamedTuple

    # set the graph seed and the market seed to the replicate number -
    return merge(settings, (graphseed = r, seed = r))
end
