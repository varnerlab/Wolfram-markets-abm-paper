# ------------------------------------------------------------------------------------------------ #
# Factory.jl
#
# The `build(...)` methods. Each method takes a model type and a NamedTuple of settings, checks the
# settings, and returns a filled model.
#
#   build(MyTraderPolicyModel, data)   the policy of a trader, with its table of next colors
#   build(MyEntryMixModel, data)       the entry mix, with its table of chances
#
# Private helper:
#
#   _percolor(value, colors)           one setting for each middle color, from one number or a Dict
# ------------------------------------------------------------------------------------------------ #

"""
    build(modeltype::Type{MyTraderPolicyModel}, data::NamedTuple) -> MyTraderPolicyModel

Build the policy of a trader from a base rule for each middle color, and fill the table of next
colors with the ladder. The colors run from `-K` to `K`, with `K = div(colors - 1, 2)`. A trader
with a middle color `s` moves one color up on a Buy signal (`1`), stays on a Hold signal (`0`), and
moves one color down on a Sell signal (`-1`): its next color is `s` plus the signal. The signal for
bin `b` is the base-3 digit of the rule number `rules[s]` at position `b + 4`, minus one. A trader
at the Buy end `K` or the Sell end `-K` returns to color `0`.

### Arguments
- `modeltype::Type{MyTraderPolicyModel}`: the type of model to build.
- `data::NamedTuple`: the settings, with the fields
    - `colors::Int64`: the number of colors, an odd number at least `3`.
    - `rules::Dict{Int64, Int64}`: middle color `s` => the rule number of its base rule, from `0` to
      `3^9 - 1`, for every middle color `-K + 1` to `K - 1` and no other color.

### Returns
- `MyTraderPolicyModel`: a policy with its `colors`, `rules`, and `table` set.

### Throws
- `ArgumentError`: `colors` is even or less than `3`, `rules` does not have exactly the middle
  colors as its keys, or a rule number is outside `0` to `3^9 - 1`.

### Example
```julia
policy = build(MyTraderPolicyModel, (colors = 5, rules = Dict(-1 => 6426, 0 => 6426, 1 => 6426)));
```
"""
function build(modeltype::Type{MyTraderPolicyModel}, data::NamedTuple)::MyTraderPolicyModel

    # initialize -
    colors = data.colors # the number of colors
    rules = Dict{Int64, Int64}(data.rules) # middle color => the rule number of its base rule

    # check the number of colors: a Buy end, a Sell end, and a color 0 halfway between them -
    if (colors < 3 || iseven(colors))
        throw(ArgumentError("colors must be an odd number, at least 3"))
    end
    K = div(colors - 1, 2) # the colors run from -K, the Sell end, to K, the Buy end

    # check that there is one base rule for each middle color, and none for the ends -
    if (sort(collect(keys(rules))) != collect((-K + 1):(K - 1)))
        throw(ArgumentError("rules needs one base rule for each middle color $(-K + 1) to $(K - 1), and no other color"))
    end

    # check that each rule number has nine base-3 digits -
    for s in (-K + 1):(K - 1)
        if (rules[s] < 0 || rules[s] >= 3^9)
            throw(ArgumentError("the base rule of color $(s) must be between 0 and 3^9 - 1"))
        end
    end

    # fill the table of next colors. Row s + K + 1 holds own color s, and column b + 5 holds bin b,
    # because Julia counts rows and columns from 1 -
    table = zeros(Int64, colors, 9) # one row per own color, one column per bin
    for s in (-K):K
        for b in -4:4
            if (s == -K || s == K)
                table[s + K + 1, b + 5] = 0 # an end of the ladder: the trader returns to color 0
            else
                table[s + K + 1, b + 5] = s + rulesignal(rules[s], b) # the color moves by the signal
            end
        end
    end

    # build and fill the model -
    model = MyTraderPolicyModel() # an empty policy
    model.colors = colors # the number of colors
    model.rules = rules # the base rule of each middle color
    model.table = table # the next color from the policy and the ladder

    # return the populated model -
    return model
end

"""
    _percolor(value::Float64, colors::Int64) -> Dict{Int64, Float64}

Turn one number into a setting for each middle color: every middle color `-K + 1` to `K - 1`, with
`K = div(colors - 1, 2)`, gets `value`. This helper is private to `build(MyEntryMixModel, ...)`.

### Arguments
- `value::Float64`: the number that every middle color uses.
- `colors::Int64`: the number of colors, an odd number at least `3`.

### Returns
- `Dict{Int64, Float64}`: middle color => `value`.

### Example
```julia
SocialGraphMarkets._percolor(0.2, 5)   # Dict(-1 => 0.2, 0 => 0.2, 1 => 0.2)
```
"""
function _percolor(value::Float64, colors::Int64)::Dict{Int64, Float64}

    # give every middle color the same number -
    K = div(colors - 1, 2) # the colors run from -K to K
    result = Dict{Int64, Float64}()
    for s in (-K + 1):(K - 1)
        result[s] = value
    end

    return result
end

"""
    _percolor(value::Dict{Int64, Float64}, colors::Int64) -> Dict{Int64, Float64}

Check a setting for each middle color and return a copy of it. The keys of `value` must be exactly
the middle colors `-K + 1` to `K - 1`, with `K = div(colors - 1, 2)`. This helper is private to
`build(MyEntryMixModel, ...)`.

### Arguments
- `value::Dict{Int64, Float64}`: middle color => the number that color uses.
- `colors::Int64`: the number of colors, an odd number at least `3`.

### Returns
- `Dict{Int64, Float64}`: a copy of `value`.

### Throws
- `ArgumentError`: the keys of `value` are not exactly the middle colors.

### Example
```julia
SocialGraphMarkets._percolor(Dict(-1 => -0.2, 0 => 0.0, 1 => 0.2), 5)
```
"""
function _percolor(value::Dict{Int64, Float64}, colors::Int64)::Dict{Int64, Float64}

    # check that the keys are exactly the middle colors -
    K = div(colors - 1, 2) # the colors run from -K to K
    if (sort(collect(keys(value))) != collect((-K + 1):(K - 1)))
        throw(ArgumentError("a setting for each color needs one number for each middle color $(-K + 1) to $(K - 1), and no other color"))
    end

    # copy the numbers, so the mix does not share a Dict with the caller -
    result = Dict{Int64, Float64}()
    for s in (-K + 1):(K - 1)
        result[s] = value[s]
    end

    return result
end

"""
    build(modeltype::Type{MyEntryMixModel}, data::NamedTuple) -> MyEntryMixModel

Build the entry mix, the distribution from which a new trader draws its base rules. For middle
color `s` and bin `b`, the chance of signal `a` is `exp(h_s ⋅ a + J_s ⋅ (b / 4) ⋅ a - μ_s ⋅ |a|)`
divided by the sum of that expression over the three signals, where `h_s`, `J_s`, and `μ_s` are the
lean, the conformity, and the Hold preference of color `s`. The largest exponent is subtracted
before `exp`, so that large settings cannot overflow.

### Arguments
- `modeltype::Type{MyEntryMixModel}`: the type of model to build.
- `data::NamedTuple`: the settings, with the fields
    - `colors::Int64`: the number of colors, an odd number at least `3`.
    - `lean`: the lean `h_s`, either one `Float64` that every middle color uses or a
      `Dict{Int64, Float64}` with one number for each middle color.
    - `conformity`: the conformity `J_s`, in the same two forms.
    - `hold`: the Hold preference `μ_s`, in the same two forms.
    - `pricesensitive::Float64`: the chance, from `0` to `1`, that a new trader is price-sensitive.

### Returns
- `MyEntryMixModel`: a mix with its `colors`, `lean`, `conformity`, `hold`, `pricesensitive`, and
  `chances` set.

### Throws
- `ArgumentError`: `colors` is even or less than `3`, a `Dict` setting does not have exactly the
  middle colors as its keys, or `pricesensitive` is outside `0` to `1`.

### Example
```julia
mix = build(MyEntryMixModel, (colors = 5, lean = Dict(-1 => -0.2, 0 => 0.0, 1 => 0.2),
    conformity = 0.0, hold = 0.0, pricesensitive = 0.0));
```
"""
function build(modeltype::Type{MyEntryMixModel}, data::NamedTuple)::MyEntryMixModel

    # initialize -
    colors = data.colors # the number of colors
    pricesensitive = Float64(data.pricesensitive) # the chance that a new trader is price-sensitive

    # check the number of colors and the chance -
    if (colors < 3 || iseven(colors))
        throw(ArgumentError("colors must be an odd number, at least 3"))
    end
    if (pricesensitive < 0.0 || pricesensitive > 1.0)
        throw(ArgumentError("pricesensitive must be between 0 and 1"))
    end
    K = div(colors - 1, 2) # the colors run from -K to K

    # turn each setting into one number for each middle color -
    lean = _percolor(data.lean, colors)
    conformity = _percolor(data.conformity, colors)
    hold = _percolor(data.hold, colors)

    # fill the chances: middle color s + K, bin b + 5, signal a + 2 -
    chances = zeros(Float64, colors - 2, 9, 3)
    exponents = zeros(Float64, 3) # the exponent of each of the three signals
    for s in (-K + 1):(K - 1)
        for b in -4:4

            # the exponent of each signal a = -1, 0, 1 -
            for a in -1:1
                exponents[a + 2] = lean[s] * a + conformity[s] * (b / 4) * a - hold[s] * abs(a)
            end

            # subtract the largest exponent, so that exp cannot overflow -
            largest = maximum(exponents)
            total = 0.0
            for a in -1:1
                chances[s + K, b + 5, a + 2] = exp(exponents[a + 2] - largest)
                total += chances[s + K, b + 5, a + 2]
            end

            # divide by the sum, so that the three chances add up to 1 -
            for a in -1:1
                chances[s + K, b + 5, a + 2] = chances[s + K, b + 5, a + 2] / total
            end
        end
    end

    # build and fill the model -
    model = MyEntryMixModel() # an empty mix
    model.colors = colors # the number of colors
    model.lean = lean # the lean of each middle color
    model.conformity = conformity # the conformity of each middle color
    model.hold = hold # the Hold preference of each middle color
    model.pricesensitive = pricesensitive # the chance of a price-sensitive trader
    model.chances = chances # the chance of each signal

    # return the populated model -
    return model
end
