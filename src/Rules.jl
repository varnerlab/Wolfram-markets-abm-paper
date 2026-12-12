# ------------------------------------------------------------------------------------------------ #
# Rules.jl
#
# Rule numbers of the base rules. The neighborhood bins run from -B to B, so a market with `bins`
# bins has bins = 2B + 1, an odd number at least 3. The largest step D, the setting `maxstep`, is a
# whole number at least 1. A base rule gives a signal a_b, a whole number from -D to D, for each bin
# b = -B, ..., B. A positive signal is a Buy signal, a negative signal is a Sell signal, and the
# signal 0 is the Hold signal. A trader at a middle color moves by the size |a_b| in colors, up on a
# Buy signal and down on a Sell signal, except that a step that would pass an end of the ladder
# stops at that end. The rule number R of a base rule reads the signals as the digits of a number
# in base 2D + 1:
#
#   R = sum over b = -B..B of (a_b + D) * (2D + 1)^(b + B),
#
# so R runs from 0 (the signal -D at every bin) to (2D + 1)^bins - 1 (the signal D at every bin),
# and `rulesignals(R, bins, maxstep)[1]` is the signal at bin -B and
# `rulesignals(R, bins, maxstep)[bins]` is the signal at bin B. A rule number means a different base
# rule at a different largest step D. Every rule number must fit in an Int64, so the number of bins
# is at most 39 for D = 1, 27 for D = 2, 21 for D = 3, and 19 for D = 4. No table of rules is
# stored: the functions rulesignals(...) and ruletraits(...) read every digit of a rule number in
# base 2D + 1 in a loop, and the functions rulesignal(...) and _rulesignal(...) read only the digit
# of the bin b that they take as an argument.
#
# Public functions:
#
#   rulesignals(rule, bins, maxstep)      the signals of a base rule, for bins -B to B
#   rulenumber(signals, maxstep)          the rule number of a vector of signals (the inverse of rulesignals)
#   rulesignal(rule, b, bins, maxstep)    one signal of a base rule, read from one digit in base 2D + 1
#   ruletraits(rule, bins, maxstep)       the mean signal, signal slope, Hold share, and resting signal of a base rule
#   policy(s, b)                          the signal of a MyTraderPolicyModel for own color s and bin b
#   policytraits(policy)                  the mean of each field of ruletraits over the base rules of a policy
#   drawrule(rng, mix, s)                 one base rule for middle color s, drawn from an entry mix
#   drawpolicy(rng, mix)                  a policy with one drawn base rule for each middle color
#
# Private helpers (a leading underscore marks a name that callers should not use):
#
#   _checkbins(bins, maxstep)             checks the number of bins and the largest step
#   _rulepowers(bins, maxstep)            the powers of 2D + 1, from the power 0 to the power bins
#   _rulesignal(rule, b, powers, maxstep) one signal of a base rule, read with the powers of _rulepowers
# ------------------------------------------------------------------------------------------------ #

"""
    _checkbins(bins::Int64, maxstep::Int64) -> Nothing

Check the number of bins and the largest step `D`, the setting `maxstep`. The bins run from `-B` to `B`, so
the number of bins is `2B + 1`, an odd number at least `3`. The signals of a base rule run from `-D` to `D`,
so the largest step is a whole number at least `1`. A base rule has one digit in base `2D + 1` for each bin,
and there are `(2D + 1)^bins` base rules, a number that must fit in an `Int64`, so that every rule number
fits too. The number of bins is therefore at most `39` for `D = 1`, `27` for `D = 2`, `21` for `D = 3`, and
`19` for `D = 4`. This helper is private to the rule code and the builders.

### Arguments
- `bins::Int64`: the number of bins.
- `maxstep::Int64`: the largest step `D`.

### Returns
- `nothing`.

### Throws
- `ArgumentError`: `maxstep` is less than `1`, `bins` is even or less than `3`, or `(2 ⋅ maxstep + 1)^bins`
  does not fit in an `Int64`.

### Example
```julia
SocialGraphMarkets._checkbins(9, 1)    # nothing
SocialGraphMarkets._checkbins(29, 2)   # throws an ArgumentError: 5^29 does not fit in an Int64
```
"""
function _checkbins(bins::Int64, maxstep::Int64)::Nothing

    # the largest step is a whole number at least 1 -
    if (maxstep < 1)
        throw(ArgumentError("maxstep must be at least 1, but it is $(maxstep)"))
    end

    # the number of bins is odd and at least 3 -
    if (bins < 3 || iseven(bins))
        throw(ArgumentError("bins must be an odd number, at least 3, but it is $(bins)"))
    end

    # the base of the digits of a rule number, 2 * maxstep + 1, fits in an Int64 -
    if (maxstep > div(typemax(Int64) - 1, 2))
        throw(ArgumentError("2 ⋅ maxstep + 1 must fit in an Int64, but maxstep is $(maxstep)"))
    end

    # the number of base rules, (2 * maxstep + 1)^bins, fits in an Int64: multiply by the base once for each bin,
    # and stop before a product would pass typemax(Int64) -
    base = 2 * maxstep + 1 # the base of the digits of a rule number
    number = 1 # the power of the base after the bins counted so far
    for j in 1:bins
        if (number > div(typemax(Int64), base)) # the product number * base would pass typemax(Int64)
            throw(ArgumentError("the $(base)^$(bins) base rules of $(bins) bins with maxstep = $(maxstep) do not fit in an Int64"))
        end
        number = number * base
    end

    return nothing
end

"""
    _rulepowers(bins::Int64, maxstep::Int64) -> Vector{Int64}

Return the powers of `2D + 1` from the power `0` to the power `bins`, where `D` is the largest step, the
setting `maxstep`. Entry `j` is `(2D + 1)^(j - 1)`, the weight of the digit at bin `j - B - 1` of a rule
number, with `B = div(bins - 1, 2)`. The last entry, `(2D + 1)^bins`, is the number of base rules, one more
than the largest rule number. The market builder `build(MySocialMarketModel, ...)` stores the result in the
field `powers` of the market, so that a step reads a digit with `_rulesignal(...)` and computes no power.
This helper is private to the rule code and the builders.

### Arguments
- `bins::Int64`: the number of bins, an odd number at least `3`, with `(2 ⋅ maxstep + 1)^bins` at most
  `2^63 - 1`.
- `maxstep::Int64`: the largest step `D`, a whole number at least `1`.

### Returns
- `Vector{Int64}`: the `bins + 1` powers, from `(2D + 1)^0 = 1` to `(2D + 1)^bins`.

### Throws
- `ArgumentError`: `maxstep` is less than `1`, `bins` is even or less than `3`, or `(2 ⋅ maxstep + 1)^bins`
  does not fit in an `Int64`.

### Example
```julia
SocialGraphMarkets._rulepowers(5, 2)   # [1, 5, 25, 125, 625, 3125]: 3125 base rules of five bins with D = 2
```
"""
function _rulepowers(bins::Int64, maxstep::Int64)::Vector{Int64}

    # check the number of bins and the largest step, so that every power fits in an Int64 -
    _checkbins(bins, maxstep)

    # entry 1 is the power 0, and each later entry is the base 2 * maxstep + 1 times the entry before it -
    base = 2 * maxstep + 1 # the base of the digits of a rule number
    powers = Vector{Int64}(undef, bins + 1)
    powers[1] = 1
    for j in 2:(bins + 1)
        powers[j] = base * powers[j - 1]
    end

    return powers
end

"""
    _rulesignal(rule::Int64, b::Int64, powers::Vector{Int64}, maxstep::Int64) -> Int64

Return the signal of the base rule with rule number `rule` at bin `b`, read with the powers that
`_rulepowers(bins, maxstep)` returns. The signal is the digit of `rule` in base `2D + 1` at the power `b + B`,
minus `D`, where `D` is the largest step, the setting `maxstep`, and `B = div(bins - 1, 2)`. The vector
`powers` has `bins + 1` entries, so the function finds `B` from the length of `powers`, and the last entry of
`powers` is the number of base rules. The function computes no power and allocates nothing. The step of the
market calls this function with the powers `market.powers`. This helper is private to the rule code and the
market code.

### Arguments
- `rule::Int64`: the rule number, from `0` to `powers[end] - 1`.
- `b::Int64`: the neighborhood bin, from `-B` to `B`.
- `powers::Vector{Int64}`: the powers of `2D + 1`, from `_rulepowers(bins, maxstep)`.
- `maxstep::Int64`: the largest step `D`, the same largest step that `powers` was made with.

### Returns
- `Int64`: the signal at bin `b`, a whole number from `-D` to `D`.

### Throws
- `ArgumentError`: `rule` is outside `0` to `powers[end] - 1`, or `b` is outside `-B` to `B`.

### Example
```julia
powers = SocialGraphMarkets._rulepowers(5, 2);
SocialGraphMarkets._rulesignal(2930, 2, powers, 2)   # 2, the signal of rule 2930 at bin 2 with five bins and D = 2
```
"""
function _rulesignal(rule::Int64, b::Int64, powers::Vector{Int64}, maxstep::Int64)::Int64

    # check the rule number: the last entry of powers is the number of base rules -
    if (rule < 0 || rule >= powers[end])
        throw(ArgumentError("The rule number must be from 0 to $(powers[end]) - 1, but it is $(rule)."))
    end

    # check the bin: powers has bins + 1 entries, and bins = 2B + 1 -
    B = div(length(powers) - 2, 2) # the bins run from -B to B
    if (b < -B || b > B)
        throw(ArgumentError("The bin must be from $(-B) to $(B), but it is $(b)."))
    end

    # read one digit in base 2 * maxstep + 1: bin -B is the digit at the power 0, held in entry 1 of powers, so bin b
    # is the digit at entry b + B + 1. The digit 0 to 2 * maxstep is the signal -maxstep to maxstep -
    return (rule ÷ powers[b + B + 1]) % (2 * maxstep + 1) - maxstep
end

"""
    rulesignals(rule::Int64, bins::Int64, maxstep::Int64) -> Vector{Int64}

Return the signals of the base rule with rule number `rule`, for the bins `-B` to `B`, with
`B = div(bins - 1, 2)`. The first entry is the signal at bin `-B` and the last entry is the signal at bin `B`.
A signal is a whole number from `-D` to `D`, where `D` is the largest step, the setting `maxstep`: a positive
signal is a Buy signal, a negative signal is a Sell signal, and the signal `0` is the Hold signal. Signal
`a_b` is the digit of `rule` in base `2D + 1` at the power `b + B`, minus `D`.

### Arguments
- `rule::Int64`: the rule number, from `0` to `(2 ⋅ maxstep + 1)^bins - 1`.
- `bins::Int64`: the number of bins, an odd number at least `3`, with `(2 ⋅ maxstep + 1)^bins` at most
  `2^63 - 1`.
- `maxstep::Int64`: the largest step `D`, a whole number at least `1`.

### Returns
- `Vector{Int64}`: the `bins` signals, each a whole number from `-maxstep` to `maxstep`.

### Throws
- `ArgumentError`: `maxstep` is less than `1`, `bins` is even or less than `3`, `(2 ⋅ maxstep + 1)^bins` does
  not fit in an `Int64`, or `rule` is outside `0` to `(2 ⋅ maxstep + 1)^bins - 1`.

### Example
```julia
rulesignals(377, 9, 1)    # [1, 1, 1, 0, 0, 0, -1, -1, -1]
rulesignals(2930, 5, 2)   # [-2, -1, 0, 1, 2]
```
"""
function rulesignals(rule::Int64, bins::Int64, maxstep::Int64)::Vector{Int64}

    # check the number of bins, the largest step, and the rule number -
    _checkbins(bins, maxstep)
    base = 2 * maxstep + 1 # the base of the digits of a rule number
    if (rule < 0 || rule >= base^bins)
        throw(ArgumentError("The rule number must be from 0 to $(base)^$(bins) - 1, but it is $(rule)."))
    end

    # read the digits of the rule number in base 2 * maxstep + 1, one for each bin -
    signals = Vector{Int64}(undef, bins)
    remainder = rule # the rule number with the digits of the bins already read removed
    for j in 1:bins
        signals[j] = remainder % base - maxstep # the digit 0 to 2 * maxstep is the signal -maxstep to maxstep
        remainder = remainder ÷ base # move to the next digit
    end

    return signals
end

"""
    rulenumber(signals::Vector{Int64}, maxstep::Int64) -> Int64

Return the rule number of a vector of signals, the inverse of `rulesignals(...)`. The number of bins is the
length of `signals`. The first entry of `signals` is the signal at bin `-B` and the last entry is the signal
at bin `B`, with `B = div(length(signals) - 1, 2)`. The rule number reads the signals as the digits of a
number in base `2D + 1`, where `D` is the largest step, the setting `maxstep`: the sum of
`(a_b + D) ⋅ (2D + 1)^(b + B)` over the bins `b`.

### Arguments
- `signals::Vector{Int64}`: one signal for each bin, each a whole number from `-maxstep` to `maxstep`. The
  number of signals is an odd number at least `3`, with `(2 ⋅ maxstep + 1)^length(signals)` at most
  `2^63 - 1`.
- `maxstep::Int64`: the largest step `D`, a whole number at least `1`.

### Returns
- `Int64`: the rule number, from `0` to `(2 ⋅ maxstep + 1)^length(signals) - 1`.

### Throws
- `ArgumentError`: the number of signals is even or less than `3`, `maxstep` is less than `1`,
  `(2 ⋅ maxstep + 1)^length(signals)` does not fit in an `Int64`, or an entry is outside `-maxstep` to
  `maxstep`.

### Example
```julia
rulenumber(fill(0, 9), 1)             # 9841, the rule that holds at every one of nine bins
rulenumber([-2, -1, 0, 1, 2], 2)      # 2930
```
"""
function rulenumber(signals::Vector{Int64}, maxstep::Int64)::Int64

    # check that the number of signals is a valid number of bins, an odd number at least 3 -
    bins = length(signals) # one signal for each bin
    if (bins < 3 || iseven(bins))
        throw(ArgumentError("the number of signals must be an odd number, at least 3, but it is $(bins)"))
    end

    # check the largest step, and that the rule numbers of this many bins fit in an Int64 -
    _checkbins(bins, maxstep)

    # add up (a_b + maxstep) * (2 * maxstep + 1)^(b + B) over the bins -
    base = 2 * maxstep + 1 # the base of the digits of a rule number
    rule = 0
    weight = 1 # the weight of digit j, the power (2 * maxstep + 1)^(j - 1)
    for j in 1:bins
        if (signals[j] < -maxstep || signals[j] > maxstep)
            throw(ArgumentError("A signal must be a whole number from $(-maxstep) to $(maxstep), but entry $(j) is $(signals[j])."))
        end
        rule += (signals[j] + maxstep) * weight
        weight = weight * base # the weight of the next digit; after the last bin it is the number of base rules, which fits
    end

    return rule
end

"""
    rulesignal(rule::Int64, b::Int64, bins::Int64, maxstep::Int64) -> Int64

Return the signal of the base rule with rule number `rule` at bin `b`: the digit of `rule` in base `2D + 1` at
the power `b + B`, minus `D`, where `D` is the largest step, the setting `maxstep`, and
`B = div(bins - 1, 2)`. The function reads the one digit and allocates nothing.

### Arguments
- `rule::Int64`: the rule number, from `0` to `(2 ⋅ maxstep + 1)^bins - 1`.
- `b::Int64`: the neighborhood bin, from `-B` to `B`.
- `bins::Int64`: the number of bins, an odd number at least `3`, with `(2 ⋅ maxstep + 1)^bins` at most
  `2^63 - 1`.
- `maxstep::Int64`: the largest step `D`, a whole number at least `1`.

### Returns
- `Int64`: the signal at bin `b`, a whole number from `-maxstep` to `maxstep`: a positive signal is a Buy
  signal, a negative signal is a Sell signal, and the signal `0` is the Hold signal.

### Throws
- `ArgumentError`: `maxstep` is less than `1`, `bins` is even or less than `3`, `(2 ⋅ maxstep + 1)^bins` does
  not fit in an `Int64`, `rule` is outside `0` to `(2 ⋅ maxstep + 1)^bins - 1`, or `b` is outside `-B` to
  `B`.

### Example
```julia
rulesignal(6426, 3, 9, 1)   # 1, the signal of rule 6426 at bin 3 with nine bins and D = 1
rulesignal(2930, 2, 5, 2)   # 2, the signal of rule 2930 at bin 2 with five bins and D = 2
```
"""
function rulesignal(rule::Int64, b::Int64, bins::Int64, maxstep::Int64)::Int64

    # check the number of bins, the largest step, the rule number, and the bin -
    _checkbins(bins, maxstep)
    B = div(bins - 1, 2) # the bins run from -B to B
    base = 2 * maxstep + 1 # the base of the digits of a rule number
    if (rule < 0 || rule >= base^bins)
        throw(ArgumentError("The rule number must be from 0 to $(base)^$(bins) - 1, but it is $(rule)."))
    end
    if (b < -B || b > B)
        throw(ArgumentError("The bin must be from $(-B) to $(B), but it is $(b)."))
    end

    # read one digit in base 2 * maxstep + 1: bin -B is the digit at the power 0, so bin b is the digit at the power
    # b + B. The digit 0 to 2 * maxstep is the signal -maxstep to maxstep -
    return (rule ÷ base^(b + B)) % base - maxstep
end

"""
    ruletraits(rule::Int64, bins::Int64, maxstep::Int64) -> NamedTuple

Return the four traits of the base rule with rule number `rule`, with `B = div(bins - 1, 2)`. Write `a_b`
for the signal at bin `b`, a whole number from `-D` to `D`, where `D` is the largest step, the setting
`maxstep`. The mean signal of a base rule is the mean of its `bins` signals `a_b`, in colors for each step,
from `-D` to `D`. The signal slope of a base rule is the least-squares slope of its signals `a_b` against the
bin `b`, which is the sum of `b ⋅ a_b` over the bins divided by `B ⋅ (B + 1) ⋅ (2B + 1) / 3`, the sum of
`b^2` over the bins. The Hold share of a base rule is the share of its signals that are Hold (`0`), and its
resting signal is the signal `a_0` at bin `0`. The traits are not divided by the largest step `D`. The
function reads the digits of the rule number in a loop and allocates nothing.

### Arguments
- `rule::Int64`: the rule number, from `0` to `(2 ⋅ maxstep + 1)^bins - 1`.
- `bins::Int64`: the number of bins, an odd number at least `3`, with `(2 ⋅ maxstep + 1)^bins` at most
  `2^63 - 1`.
- `maxstep::Int64`: the largest step `D`, a whole number at least `1`.

### Returns
- `NamedTuple`: the fields `meansignal`, the mean signal; `slope`, the signal slope; `holdshare`,
  the Hold share; and `rest`, the resting signal.

### Throws
- `ArgumentError`: `maxstep` is less than `1`, `bins` is even or less than `3`, `(2 ⋅ maxstep + 1)^bins` does
  not fit in an `Int64`, or `rule` is outside `0` to `(2 ⋅ maxstep + 1)^bins - 1`.

### Example
```julia
ruletraits(19305, 9, 1).slope   # 0.3
ruletraits(2930, 5, 2).slope    # 1.0, the signal slope of the signals -2, -1, 0, 1, 2
```
"""
function ruletraits(rule::Int64, bins::Int64, maxstep::Int64)::NamedTuple

    # check the number of bins, the largest step, and the rule number -
    _checkbins(bins, maxstep)
    B = div(bins - 1, 2) # the bins run from -B to B
    base = 2 * maxstep + 1 # the base of the digits of a rule number
    if (rule < 0 || rule >= base^bins)
        throw(ArgumentError("The rule number must be from 0 to $(base)^$(bins) - 1, but it is $(rule)."))
    end

    # go through the bins, read each signal from its digit, and accumulate the sums -
    total = 0 # the sum of the signals
    weighted = 0 # the sum of b * a_b
    holds = 0 # the number of Hold signals
    remainder = rule # the rule number with the digits of the bins already read removed
    for j in 1:bins
        signal = remainder % base - maxstep # the digit 0 to 2 * maxstep is the signal -maxstep to maxstep
        remainder = remainder ÷ base # move to the next digit
        total += signal
        weighted += (j - B - 1) * signal # the bin of digit j is j - B - 1
        if (signal == 0)
            holds += 1
        end
    end

    # the resting signal is the digit at bin 0, which is the digit at the power B -
    rest = (rule ÷ base^B) % base - maxstep

    # the sum of b^2 over the bins is B ⋅ (B + 1) ⋅ (2B + 1) / 3, a whole number -
    squares = div(B * (B + 1) * (2 * B + 1), 3)

    return (meansignal = total / bins, slope = weighted / squares, holdshare = holds / bins, rest = rest)
end

"""
    (policy::MyTraderPolicyModel)(s::Int64, b::Int64) -> Int64

Call a `MyTraderPolicyModel` like a function: the call `policy(s, b)` returns the signal of the policy
for own color `s` and bin `b`, a whole number from `-D` to `D`, where `D = policy.maxstep` is the largest
step. The signal is the digit in base `2D + 1` at the power `b + B` of the rule number of the base rule that
the policy gives the middle color `s`, minus `D`, with `B = div(policy.bins - 1, 2)`.

### Arguments
- `policy::MyTraderPolicyModel`: the policy.
- `s::Int64`: the own color, a middle color from `-K + 1` to `K - 1`, with
  `K = div(policy.colors - 1, 2)`. A trader at either end of the ladder uses no signal: it returns to
  color `0`, or, in a market with the fill rule `LimitPriceFill(tolerance)` or `ChanceFill(chance)`, stays at
  its end while its order waits in a queue, unless a forced panic moves it to the Sell end.
- `b::Int64`: the bin, from `-B` to `B`.

### Returns
- `Int64`: the signal, a whole number from `-policy.maxstep` to `policy.maxstep`: a positive signal is a
  Buy signal, a negative signal is a Sell signal, and the signal `0` is the Hold signal.

### Throws
- `ArgumentError`: `s` is not a middle color, or `b` is outside `-B` to `B`.

### Example
```julia
policy = build(MyTraderPolicyModel, (colors = 5, bins = 9, maxstep = 1, rules = Dict(-1 => 6426, 0 => 6426, 1 => 6426)));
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
    return rulesignal(policy.rules[s], b, policy.bins, policy.maxstep)
end

"""
    policytraits(policy::MyTraderPolicyModel) -> NamedTuple

Return the four traits of a policy: the mean of each field of
`ruletraits(rule, policy.bins, policy.maxstep)` over the base rules of the policy, one base rule for each
middle color. The mean signal of a base rule is the mean of its signals, the signal slope of a base rule
is the least-squares slope of its signals against the bin `b`, the Hold share of a base rule is the share
of its signals that are Hold, and the resting signal of a base rule is its signal at bin `0`. The traits are
not divided by the largest step `policy.maxstep`.

### Arguments
- `policy::MyTraderPolicyModel`: the policy.

### Returns
- `NamedTuple`: the fields `meansignal`, the mean signal; `slope`, the signal slope; `holdshare`, the
  Hold share; and `rest`, the resting signal; each the mean over the base rules of the policy.

### Example
```julia
policy = build(MyTraderPolicyModel, (colors = 5, bins = 9, maxstep = 1, rules = Dict(-1 => 6426, 0 => 6426, 1 => 6426)));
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
        traits = ruletraits(policy.rules[s], policy.bins, policy.maxstep)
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

Draw one base rule for middle color `s` from an entry mix. A signal is a whole number from `-D` to `D`,
where `D = mix.maxstep` is the largest step. The function draws one signal for each bin from `-B` to `B`,
with `B = div(mix.bins - 1, 2)`, in that order, using one `rand(rng)` call per bin, for every largest step.
For each bin, the function adds up the chances of the signals from the signal `-D` upward, starting the
running sum at `0.0`, and a draw `u` gives the first signal whose running sum is above `u`, or the signal `D`
when `u` is not less than the last running sum. With `D = 1` and the chances `p(Sell)`, `p(Hold)`, and
`p(Buy)` for the bin, a draw `u` gives Sell if `u < p(Sell)`, Hold if `u < p(Sell) + p(Hold)`, and Buy
otherwise. The signals make the rule number.

### Arguments
- `rng::AbstractRNG`: the random number generator.
- `mix::MyEntryMixModel`: the entry mix.
- `s::Int64`: the middle color, from `-K + 1` to `K - 1`, with `K = div(mix.colors - 1, 2)`.

### Returns
- `Int64`: the rule number of the drawn base rule, from `0` to `(2 ⋅ mix.maxstep + 1)^mix.bins - 1`.

### Throws
- `ArgumentError`: `s` is not a middle color.

### Example
```julia
mix = build(MyEntryMixModel, (colors = 5, bins = 9, maxstep = 1, lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0));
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
    maxstep = mix.maxstep # the largest step D: the signals run from -D to D
    signals = zeros(Int64, mix.bins)
    for j in 1:mix.bins
        u = rand(rng) # one uniform draw for this bin
        signal = maxstep # the signal when u is not less than the last running sum
        running = 0.0 # the running sum of the chances, from the signal -maxstep upward
        for a in (-maxstep):maxstep
            running += mix.chances[s + K, j, a + maxstep + 1] # index a + maxstep + 1 holds the signal a
            if (u < running) # the first running sum above u chooses the signal
                signal = a
                break
            end
        end
        signals[j] = signal
    end

    return rulenumber(signals, maxstep)
end

"""
    drawpolicy(rng::AbstractRNG, mix::MyEntryMixModel) -> MyTraderPolicyModel

Draw a policy from an entry mix: one base rule for each middle color, drawn with `drawrule(...)`
from color `-K + 1` up to color `K - 1`, with `K = div(mix.colors - 1, 2)`. The policy has the number of
colors, the number of bins, and the largest step of the entry mix.

### Arguments
- `rng::AbstractRNG`: the random number generator.
- `mix::MyEntryMixModel`: the entry mix.

### Returns
- `MyTraderPolicyModel`: a policy with the drawn base rules.

### Example
```julia
mix = build(MyEntryMixModel, (colors = 5, bins = 9, maxstep = 1, lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0));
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

    # build the policy with the colors, the bins, and the largest step of the entry mix -
    return build(MyTraderPolicyModel, (colors = mix.colors, bins = mix.bins, maxstep = mix.maxstep, rules = rules))
end
