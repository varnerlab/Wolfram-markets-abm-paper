# ------------------------------------------------------------------------------------------------ #
# Rules.jl
#
# Rule numbers of the base rules. The neighborhood bins run from -B to B, so a market with `bins`
# bins has bins = 2B + 1, an odd number from 3 to 39. A base rule gives a signal a_b in {-1, 0, 1}
# for each bin b = -B, ..., B. A signal uses the one code of the package: Buy = 1, Hold = 0,
# Sell = -1. The rule number R of a base rule is
#
#   R = sum over b = -B..B of (a_b + 1) * 3^(b + B),
#
# so R runs from 0 (all Sell) to 3^bins - 1 (all Buy), and `rulesignals(R, bins)[1]` is the signal
# at bin -B and `rulesignals(R, bins)[bins]` is the signal at bin B. Every function reads the
# base-3 digits of the rule number in a loop, so no table of rules is stored.
#
# Public functions:
#
#   rulesignals(rule, bins)      the signals of a base rule, for bins -B to B
#   rulenumber(signals)          the rule number of a vector of signals (the inverse of rulesignals)
#   rulesignal(rule, b, bins)    one signal of a base rule, read from one base-3 digit
#   ruletraits(rule, bins)       the mean signal, signal slope, Hold share, and resting signal of a base rule
#   policy(s, b)                 the signal of a MyTraderPolicyModel for own color s and bin b
#   policytraits(policy)         the mean of each field of ruletraits over the base rules of a policy
#   drawrule(rng, mix, s)        one base rule for middle color s, drawn from an entry mix
#   drawpolicy(rng, mix)         a policy with one drawn base rule for each middle color
#
# Private helpers (a leading underscore marks a name that callers should not use):
#
#   _powersofthree()             the powers of three, 3^0 to 3^38, computed once for _POWERS
#   _POWERS                      the powers of three, 3^0 to 3^38
#   _checkbins(bins)             checks that the number of bins is an odd number from 3 to 39
# ------------------------------------------------------------------------------------------------ #

"""
    _powersofthree() -> Vector{Int64}

Return the powers of three from `3^0` to `3^38`, the weights of the base-3 digits of a rule number. Entry `j`
is `3^(j - 1)`, the weight of the digit at bin `j - B - 1` of a base rule with `bins` bins and
`B = div(bins - 1, 2)`. A base rule with `39` bins, the largest number of bins, has its highest digit at the
power `3^38`, and every power fits in an `Int64`. The constant `_POWERS` holds the result of the one call of
this function when the package loads. This helper is private to the rule code.

### Arguments
- None.

### Returns
- `Vector{Int64}`: the `39` powers of three, from `3^0` to `3^38`.

### Example
```julia
SocialGraphMarkets._powersofthree()[3]   # 9, the power 3^2
```
"""
function _powersofthree()::Vector{Int64}

    # entry 1 is 3^0, and each later entry is three times the entry before it -
    powers = Vector{Int64}(undef, 39)
    powers[1] = 1
    for j in 2:39
        powers[j] = 3 * powers[j - 1]
    end

    return powers
end

# the powers of three, 3^0 to 3^38, computed once when the package loads; entry j is 3^(j - 1), the weight of
# the digit at bin j - B - 1 -
const _POWERS = _powersofthree()

"""
    _checkbins(bins::Int64) -> Nothing

Check the number of bins. The bins run from `-B` to `B`, so the number of bins is `2B + 1`, an odd number. A
base rule has one base-3 digit for each bin, and the rule number of a base rule must fit in an `Int64`, so
the number of bins is at most `39`. This helper is private to the rule code and the builders.

### Arguments
- `bins::Int64`: the number of bins.

### Returns
- `nothing`.

### Throws
- `ArgumentError`: `bins` is even, less than `3`, or more than `39`.

### Example
```julia
SocialGraphMarkets._checkbins(9)   # nothing
```
"""
function _checkbins(bins::Int64)::Nothing

    # the number of bins is odd, from 3 to 39 -
    if (bins < 3 || bins > 39 || iseven(bins))
        throw(ArgumentError("bins must be an odd number from 3 to 39, but it is $(bins)"))
    end

    return nothing
end

"""
    rulesignals(rule::Int64, bins::Int64) -> Vector{Int64}

Return the signals of the base rule with rule number `rule`, for the bins `-B` to `B`, with
`B = div(bins - 1, 2)`. The first entry is the signal at bin `-B` and the last entry is the signal at bin `B`.
A signal is `1` for Buy, `0` for Hold, and `-1` for Sell.

### Arguments
- `rule::Int64`: the rule number, from `0` to `3^bins - 1`.
- `bins::Int64`: the number of bins, an odd number from `3` to `39`.

### Returns
- `Vector{Int64}`: the `bins` signals, with entries in `{-1, 0, 1}`.

### Throws
- `ArgumentError`: `bins` is not an odd number from `3` to `39`, or `rule` is outside `0` to `3^bins - 1`.

### Example
```julia
rulesignals(377, 9)   # [1, 1, 1, 0, 0, 0, -1, -1, -1]
```
"""
function rulesignals(rule::Int64, bins::Int64)::Vector{Int64}

    # check the number of bins and the rule number -
    _checkbins(bins)
    if (rule < 0 || rule >= 3 * _POWERS[bins])
        throw(ArgumentError("The rule number must be from 0 to 3^$(bins) - 1, but it is $(rule)."))
    end

    # read the base-3 digits of the rule number, one for each bin -
    signals = Vector{Int64}(undef, bins)
    remainder = rule # the rule number with the digits of the bins already read removed
    for j in 1:bins
        signals[j] = remainder % 3 - 1 # digit 0, 1, 2 is Sell, Hold, Buy
        remainder = remainder ÷ 3 # move to the next digit
    end

    return signals
end

"""
    rulenumber(signals::Vector{Int64}) -> Int64

Return the rule number of a vector of signals, the inverse of `rulesignals(...)`. The number of bins is the
length of `signals`. The first entry of `signals` is the signal at bin `-B` and the last entry is the signal
at bin `B`, with `B = div(length(signals) - 1, 2)`.

### Arguments
- `signals::Vector{Int64}`: one signal for each bin, each `1` (Buy), `0` (Hold), or `-1` (Sell). The number of
  signals is an odd number from `3` to `39`.

### Returns
- `Int64`: the rule number, from `0` to `3^length(signals) - 1`.

### Throws
- `ArgumentError`: the number of signals is not an odd number from `3` to `39`, or an entry is not `-1`,
  `0`, or `1`.

### Example
```julia
rulenumber(fill(0, 9))   # 9841, the rule that holds at every one of nine bins
```
"""
function rulenumber(signals::Vector{Int64})::Int64

    # check that the number of signals is a valid number of bins, an odd number from 3 to 39 -
    bins = length(signals) # one signal for each bin
    if (bins < 3 || bins > 39 || iseven(bins))
        throw(ArgumentError("the number of signals must be an odd number from 3 to 39, but it is $(bins)"))
    end

    # add up (a_b + 1) * 3^(b + B) over the bins -
    rule = 0
    for j in 1:bins
        if (signals[j] < -1 || signals[j] > 1)
            throw(ArgumentError("A signal must be -1, 0, or 1, but entry $(j) is $(signals[j])."))
        end
        rule += (signals[j] + 1) * _POWERS[j]
    end

    return rule
end

"""
    rulesignal(rule::Int64, b::Int64, bins::Int64) -> Int64

Return the signal of the base rule with rule number `rule` at bin `b`, the base-3 digit of `rule` at position
`b + B`, minus one, with `B = div(bins - 1, 2)`. The function reads the one digit and allocates nothing.

### Arguments
- `rule::Int64`: the rule number, from `0` to `3^bins - 1`.
- `b::Int64`: the neighborhood bin, from `-B` to `B`.
- `bins::Int64`: the number of bins, an odd number from `3` to `39`.

### Returns
- `Int64`: the signal at bin `b`: `1` for Buy, `0` for Hold, and `-1` for Sell.

### Throws
- `ArgumentError`: `bins` is not an odd number from `3` to `39`, `rule` is outside `0` to `3^bins - 1`, or
  `b` is outside `-B` to `B`.

### Example
```julia
rulesignal(6426, 3, 9)   # 1, the signal of rule 6426 at bin 3 with nine bins
```
"""
function rulesignal(rule::Int64, b::Int64, bins::Int64)::Int64

    # check the number of bins, the rule number, and the bin -
    _checkbins(bins)
    B = div(bins - 1, 2) # the bins run from -B to B
    if (rule < 0 || rule >= 3 * _POWERS[bins])
        throw(ArgumentError("The rule number must be from 0 to 3^$(bins) - 1, but it is $(rule)."))
    end
    if (b < -B || b > B)
        throw(ArgumentError("The bin must be from $(-B) to $(B), but it is $(b)."))
    end

    # read one base-3 digit: bin -B is the digit at power 3^0, so bin b is at power 3^(b + B) -
    return (rule ÷ _POWERS[b + B + 1]) % 3 - 1
end

"""
    ruletraits(rule::Int64, bins::Int64) -> NamedTuple

Return the four traits of the base rule with rule number `rule`, with `B = div(bins - 1, 2)`. Write `a_b`
for the signal at bin `b`. The mean signal of a base rule is the mean of its `bins` signals `a_b`. The
signal slope of a base rule is the least-squares slope of its signals `a_b` against the bin `b`, which is
the sum of `b ⋅ a_b` over the bins divided by `B ⋅ (B + 1) ⋅ (2B + 1) / 3`, the sum of `b^2` over the
bins. The Hold share of a base rule is the share of its signals that are Hold (`0`), and its resting
signal is the signal `a_0` at bin `0`. The function reads the digits of the rule number in a loop and
allocates nothing.

### Arguments
- `rule::Int64`: the rule number, from `0` to `3^bins - 1`.
- `bins::Int64`: the number of bins, an odd number from `3` to `39`.

### Returns
- `NamedTuple`: the fields `meansignal`, the mean signal; `slope`, the signal slope; `holdshare`,
  the Hold share; and `rest`, the resting signal.

### Throws
- `ArgumentError`: `bins` is not an odd number from `3` to `39`, or `rule` is outside `0` to `3^bins - 1`.

### Example
```julia
ruletraits(19305, 9).slope   # 0.3
```
"""
function ruletraits(rule::Int64, bins::Int64)::NamedTuple

    # check the number of bins and the rule number -
    _checkbins(bins)
    B = div(bins - 1, 2) # the bins run from -B to B
    if (rule < 0 || rule >= 3 * _POWERS[bins])
        throw(ArgumentError("The rule number must be from 0 to 3^$(bins) - 1, but it is $(rule)."))
    end

    # go through the bins, read each signal from its digit, and accumulate the sums -
    total = 0 # the sum of the signals
    weighted = 0 # the sum of b * a_b
    holds = 0 # the number of Hold signals
    remainder = rule # the rule number with the digits of the bins already read removed
    for j in 1:bins
        signal = remainder % 3 - 1 # digit 0, 1, 2 is Sell, Hold, Buy
        remainder = remainder ÷ 3 # move to the next digit
        total += signal
        weighted += (j - B - 1) * signal # the bin of digit j is j - B - 1
        if (signal == 0)
            holds += 1
        end
    end

    # the resting signal is the digit at bin 0, which is the digit at position B + 1 -
    rest = (rule ÷ _POWERS[B + 1]) % 3 - 1

    # the sum of b^2 over the bins is B ⋅ (B + 1) ⋅ (2B + 1) / 3, a whole number -
    squares = div(B * (B + 1) * (2 * B + 1), 3)

    return (meansignal = total / bins, slope = weighted / squares, holdshare = holds / bins, rest = rest)
end

"""
    (policy::MyTraderPolicyModel)(s::Int64, b::Int64) -> Int64

Call a `MyTraderPolicyModel` like a function: the call `policy(s, b)` returns the signal of the policy
for own color `s` and bin `b`, Buy (`1`), Hold (`0`), or Sell (`-1`). The signal is the base-3 digit at
position `b + B` of the rule number of the base rule that the policy gives the middle color `s`,
minus one, with `B = div(policy.bins - 1, 2)`.

### Arguments
- `policy::MyTraderPolicyModel`: the policy.
- `s::Int64`: the own color, a middle color from `-K + 1` to `K - 1`, with
  `K = div(policy.colors - 1, 2)`. A trader at either end of the ladder uses no signal: it returns to
  color `0`, or, in a market with the fill rule `LimitPriceFill(tolerance)` or `ChanceFill(chance)`, stays at
  its end while its order waits in a queue, unless a forced panic moves it to the Sell end.
- `b::Int64`: the bin, from `-B` to `B`.

### Returns
- `Int64`: the signal: `1` Buy, `0` Hold, or `-1` Sell.

### Throws
- `ArgumentError`: `s` is not a middle color, or `b` is outside `-B` to `B`.

### Example
```julia
policy = build(MyTraderPolicyModel, (colors = 5, bins = 9, rules = Dict(-1 => 6426, 0 => 6426, 1 => 6426)));
signal = policy(0, 3); # 1: rule 6426 signals Buy in bin 3
```
"""
function (policy::MyTraderPolicyModel)(s::Int64, b::Int64)::Int64

    # check the arguments -
    K = div(policy.colors - 1, 2) # the colors run from -K to K
    if (s < -K + 1 || s > K - 1)
        throw(ArgumentError("s must be a middle color from $(-K + 1) to $(K - 1)"))
    end
    B = div(policy.bins - 1, 2) # the bins run from -B to B
    if (b < -B || b > B)
        throw(ArgumentError("b must be between $(-B) and $(B)"))
    end

    # read the signal of the base rule of color s at bin b -
    return rulesignal(policy.rules[s], b, policy.bins)
end

"""
    policytraits(policy::MyTraderPolicyModel) -> NamedTuple

Return the four traits of a policy: the mean of each field of `ruletraits(...)` over the base rules
of the policy, one base rule for each middle color. The mean signal of a base rule is the mean of its
signals, the signal slope of a base rule is the least-squares slope of its signals against the bin `b`,
the Hold share of a base rule is the share of its signals that are Hold, and the resting signal of a base
rule is its signal at bin `0`.

### Arguments
- `policy::MyTraderPolicyModel`: the policy.

### Returns
- `NamedTuple`: the fields `meansignal`, the mean signal; `slope`, the signal slope; `holdshare`, the
  Hold share; and `rest`, the resting signal; each the mean over the base rules of the policy.

### Example
```julia
policy = build(MyTraderPolicyModel, (colors = 5, bins = 9, rules = Dict(-1 => 6426, 0 => 6426, 1 => 6426)));
policytraits(policy).slope   # 11 / 60
```
"""
function policytraits(policy::MyTraderPolicyModel)::NamedTuple

    # add up the traits of the base rules, one middle color at a time -
    K = div(policy.colors - 1, 2) # the colors run from -K to K
    meansignal = 0.0 # the sum of the mean signals of the base rules
    slope = 0.0 # the sum of the signal slopes of the base rules
    holdshare = 0.0 # the sum of the Hold shares of the base rules
    rest = 0.0 # the sum of the resting signals of the base rules
    for s in (-K + 1):(K - 1)
        traits = ruletraits(policy.rules[s], policy.bins)
        meansignal += traits.meansignal
        slope += traits.slope
        holdshare += traits.holdshare
        rest += traits.rest
    end

    # divide by the number of base rules, to get the means -
    number = policy.colors - 2
    return (meansignal = meansignal / number, slope = slope / number, holdshare = holdshare / number, rest = rest / number)
end

"""
    drawrule(rng::AbstractRNG, mix::MyEntryMixModel, s::Int64) -> Int64

Draw one base rule for middle color `s` from an entry mix. The function draws one signal for each
bin from `-B` to `B`, with `B = div(mix.bins - 1, 2)`, in that order, using one `rand(rng)` call per
bin: with chances `p(Sell)`, `p(Hold)`, and `p(Buy)` for the bin, a draw `u` gives Sell if
`u < p(Sell)`, Hold if `u < p(Sell) + p(Hold)`, and Buy otherwise. The signals make the rule number.

### Arguments
- `rng::AbstractRNG`: the random number generator.
- `mix::MyEntryMixModel`: the entry mix.
- `s::Int64`: the middle color, from `-K + 1` to `K - 1`, with `K = div(mix.colors - 1, 2)`.

### Returns
- `Int64`: the rule number of the drawn base rule, from `0` to `3^mix.bins - 1`.

### Throws
- `ArgumentError`: `s` is not a middle color.

### Example
```julia
mix = build(MyEntryMixModel, (colors = 5, bins = 9, lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0));
rule = drawrule(Xoshiro(1), mix, 0);
```
"""
function drawrule(rng::AbstractRNG, mix::MyEntryMixModel, s::Int64)::Int64

    # check that s is a middle color -
    K = div(mix.colors - 1, 2) # the colors run from -K to K
    if (s < -K + 1 || s > K - 1)
        throw(ArgumentError("s must be a middle color from $(-K + 1) to $(K - 1)"))
    end

    # draw one signal for each bin, from bin -B to bin B -
    signals = zeros(Int64, mix.bins)
    for j in 1:mix.bins
        u = rand(rng) # one uniform draw for this bin
        psell = mix.chances[s + K, j, 1] # the chance of Sell (-1)
        phold = mix.chances[s + K, j, 2] # the chance of Hold (0)
        if (u < psell)
            signals[j] = -1
        elseif (u < psell + phold)
            signals[j] = 0
        else
            signals[j] = 1
        end
    end

    return rulenumber(signals)
end

"""
    drawpolicy(rng::AbstractRNG, mix::MyEntryMixModel) -> MyTraderPolicyModel

Draw a policy from an entry mix: one base rule for each middle color, drawn with `drawrule(...)`
from color `-K + 1` up to color `K - 1`, with `K = div(mix.colors - 1, 2)`.

### Arguments
- `rng::AbstractRNG`: the random number generator.
- `mix::MyEntryMixModel`: the entry mix.

### Returns
- `MyTraderPolicyModel`: a policy with the drawn base rules.

### Example
```julia
mix = build(MyEntryMixModel, (colors = 5, bins = 9, lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0));
policy = drawpolicy(Xoshiro(1), mix);
```
"""
function drawpolicy(rng::AbstractRNG, mix::MyEntryMixModel)::MyTraderPolicyModel

    # draw one base rule for each middle color, in increasing order of color -
    K = div(mix.colors - 1, 2) # the colors run from -K to K
    rules = Dict{Int64, Int64}()
    for s in (-K + 1):(K - 1)
        rules[s] = drawrule(rng, mix, s)
    end

    return build(MyTraderPolicyModel, (colors = mix.colors, bins = mix.bins, rules = rules))
end
