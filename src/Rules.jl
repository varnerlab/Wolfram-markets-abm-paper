# ------------------------------------------------------------------------------------------------ #
# Rules.jl
#
# Rule numbers of the base rules. A base rule gives a signal a_b in {-1, 0, 1} for each of the
# nine neighborhood bins b = -4, ..., 4. A signal uses the one code of the package: Buy = 1,
# Hold = 0, Sell = -1. The rule number R of a base rule is
#
#   R = sum over b = -4..4 of (a_b + 1) * 3^(b + 4),
#
# so R runs from 0 (all Sell) to 19682 (all Buy), and `rulesignals(R)[1]` is the signal at bin
# -4 and `rulesignals(R)[9]` is the signal at bin 4.
#
# Public functions:
#
#   rulesignals(rule)       the nine signals of a base rule, for bins -4 to 4
#   rulenumber(signals)     the rule number of nine signals (the inverse of rulesignals)
#   rulesignal(rule, b)     one signal of a base rule, read from a table built once at load
#   ruletraits(rule)        the mean signal, signal slope, Hold share, and resting signal of a base rule
#   policy(s, b)            the signal of a MyTraderPolicyModel for own color s and bin b
#   policytraits(policy)    the mean of each field of ruletraits over the base rules of a policy
#   drawrule(rng, mix, s)   one base rule for middle color s, drawn from an entry mix
#   drawpolicy(rng, mix)    a policy with one drawn base rule for each middle color
#
# Private helpers (a leading underscore marks a name that callers should not use):
#
#   _NRULES                 the number of base rules, 3^9 = 19683
#   _buildruletable()       builds the table of all signals of all base rules
#   _RULETABLE              that table: one row per rule number, one column per bin
#   _buildtraittable()      builds the table of the four traits of all base rules
#   _TRAITTABLE             that table: one row per rule number, one column per trait
# ------------------------------------------------------------------------------------------------ #

const _NRULES = 19683 # the number of base rules: three signals at each of nine bins, 3^9

"""
    _buildruletable() -> Matrix{Int64}

Build the table of signals for every base rule. Row `R + 1` holds the nine signals of the rule
with rule number `R`, and column `j` holds the signal at bin `j - 5`. This helper is private to
`rulesignal`.

### Arguments
- None.

### Returns
- `Matrix{Int64}`: a 19,683 by 9 matrix with entries in `{-1, 0, 1}`.

### Example
```julia
table = SocialGraphMarkets._buildruletable();
table[6427, :]   # the nine signals of rule 6426
```
"""
function _buildruletable()::Matrix{Int64}

    # initialize: one row per rule number, one column per bin -
    table = zeros(Int64, _NRULES, 9)

    # go through the rule numbers, and read the base-3 digits of each one -
    for rule in 0:(_NRULES - 1)
        remainder = rule
        for j in 1:9
            digit = remainder % 3 # the digit (a_b + 1) of the rule number at bin j - 5
            table[rule + 1, j] = digit - 1 # the signal: digit 0, 1, 2 is Sell, Hold, Buy
            remainder = remainder ÷ 3 # move to the next digit
        end
    end

    return table
end

const _RULETABLE = _buildruletable() # the table of all signals, built once when the module loads

"""
    rulesignals(rule::Int64) -> Vector{Int64}

Return the nine signals of the base rule with rule number `rule`, for bins `-4` to `4`. The
first entry is the signal at bin `-4` and the last entry is the signal at bin `4`. A signal is
`1` for Buy, `0` for Hold, and `-1` for Sell.

### Arguments
- `rule::Int64`: the rule number, from `0` to `19682`.

### Returns
- `Vector{Int64}`: the nine signals, with entries in `{-1, 0, 1}`.

### Throws
- `ArgumentError`: `rule` is outside `0` to `19682`.

### Example
```julia
rulesignals(377)   # [1, 1, 1, 0, 0, 0, -1, -1, -1]
```
"""
function rulesignals(rule::Int64)::Vector{Int64}

    # check that the rule number is in range -
    if (rule < 0 || rule >= _NRULES)
        throw(ArgumentError("The rule number must be from 0 to 19682, but it is $(rule)."))
    end

    # read the row of the table that belongs to this rule number -
    signals = Vector{Int64}(undef, 9)
    for j in 1:9
        signals[j] = _RULETABLE[rule + 1, j]
    end

    return signals
end

"""
    rulenumber(signals::Vector{Int64}) -> Int64

Return the rule number of nine signals, the inverse of `rulesignals(...)`. The first entry of
`signals` is the signal at bin `-4` and the last entry is the signal at bin `4`.

### Arguments
- `signals::Vector{Int64}`: nine signals, each `1` (Buy), `0` (Hold), or `-1` (Sell).

### Returns
- `Int64`: the rule number, from `0` to `19682`.

### Throws
- `ArgumentError`: `signals` does not have nine entries, or an entry is not `-1`, `0`, or `1`.

### Example
```julia
rulenumber(fill(0, 9))   # 9841, the rule that holds at every bin
```
"""
function rulenumber(signals::Vector{Int64})::Int64

    # check that there is one signal for each of the nine bins -
    if (length(signals) != 9)
        throw(ArgumentError("A base rule needs nine signals, but there are $(length(signals))."))
    end

    # add up (a_b + 1) * 3^(b + 4) over the bins -
    rule = 0
    weight = 1 # the power of three for the current bin
    for j in 1:9
        if (signals[j] < -1 || signals[j] > 1)
            throw(ArgumentError("A signal must be -1, 0, or 1, but entry $(j) is $(signals[j])."))
        end
        rule += (signals[j] + 1) * weight
        weight *= 3
    end

    return rule
end

"""
    rulesignal(rule::Int64, b::Int64) -> Int64

Return the signal of the base rule with rule number `rule` at bin `b`, read from a table that
the module builds once when it loads.

### Arguments
- `rule::Int64`: the rule number, from `0` to `19682`.
- `b::Int64`: the neighborhood bin, from `-4` to `4`.

### Returns
- `Int64`: the signal at bin `b`: `1` for Buy, `0` for Hold, and `-1` for Sell.

### Throws
- `ArgumentError`: `rule` is outside `0` to `19682`, or `b` is outside `-4` to `4`.

### Example
```julia
rulesignal(6426, 3)   # 1, the signal of rule 6426 at bin 3
```
"""
function rulesignal(rule::Int64, b::Int64)::Int64

    # check that the rule number and the bin are in range -
    if (rule < 0 || rule >= _NRULES)
        throw(ArgumentError("The rule number must be from 0 to 19682, but it is $(rule)."))
    end
    if (b < -4 || b > 4)
        throw(ArgumentError("The bin must be from -4 to 4, but it is $(b)."))
    end

    # read one entry of the table: column 1 is bin -4 -
    return _RULETABLE[rule + 1, b + 5]
end

"""
    ruletraits(rule::Int64) -> NamedTuple

Return the four traits of the base rule with rule number `rule`. Write `a_b` for the signal at
bin `b`. The mean signal of a base rule is the mean of its nine signals `a_b`. The signal slope
of a base rule is the least-squares slope of its nine signals `a_b` against the bin `b`, which is
the sum of `b * a_b` over the nine bins divided by `60`, the sum of `b^2` over the nine bins. The
Hold share of a base rule is the share of its nine signals that are Hold (`0`), and its resting
signal is the signal `a_0` at bin `0`.

### Arguments
- `rule::Int64`: the rule number, from `0` to `19682`.

### Returns
- `NamedTuple`: the fields `meansignal`, the mean signal; `slope`, the signal slope; `holdshare`,
  the Hold share; and `rest`, the resting signal.

### Throws
- `ArgumentError`: `rule` is outside `0` to `19682`.

### Example
```julia
ruletraits(19305).slope   # 0.3
```
"""
function ruletraits(rule::Int64)::NamedTuple

    # read the nine signals (this also checks the rule number) -
    signals = rulesignals(rule)

    # go through the bins, and accumulate the sums -
    total = 0 # the sum of the signals
    weighted = 0 # the sum of b * a_b
    holds = 0 # the number of Hold signals
    for j in 1:9
        b = j - 5 # the bin of entry j
        total += signals[j]
        weighted += b * signals[j]
        if (signals[j] == 0)
            holds += 1
        end
    end

    return (meansignal = total / 9, slope = weighted / 60, holdshare = holds / 9, rest = signals[5])
end

"""
    _buildtraittable() -> Matrix{Float64}

Build the table of the four traits of every base rule. Row `R + 1` holds the traits of the rule
with rule number `R`, in the order of the fields of `ruletraits(R)`. Column `1` holds the mean
signal, the mean of the nine signals of the rule. Column `2` holds the signal slope, the
least-squares slope of the nine signals against the bin `b`. Column `3` holds the Hold share, the
share of the nine signals that are Hold, and column `4` holds the resting signal, the signal at bin
`0`. The traits of a rule never change, so the module builds the table once when it loads. The
market code reads the traits of a rule from this table, which does not allocate, where a call to
`ruletraits(...)` would allocate a vector of nine signals. This helper is private to the rule code.

### Arguments
- None.

### Returns
- `Matrix{Float64}`: a 19,683 by 4 matrix.

### Example
```julia
table = SocialGraphMarkets._buildtraittable();
table[19306, 2]   # 0.3, the signal slope of rule 19305
```
"""
function _buildtraittable()::Matrix{Float64}

    # initialize: one row per rule number, one column per trait -
    table = zeros(Float64, _NRULES, 4)

    # go through the rule numbers, and store the four traits of each rule -
    for rule in 0:(_NRULES - 1)
        traits = ruletraits(rule)
        table[rule + 1, 1] = traits.meansignal
        table[rule + 1, 2] = traits.slope
        table[rule + 1, 3] = traits.holdshare
        table[rule + 1, 4] = traits.rest
    end

    # return the table -
    return table
end

const _TRAITTABLE = _buildtraittable() # the table of the traits of all rules, built once when the module loads

"""
    (policy::MyTraderPolicyModel)(s::Int64, b::Int64) -> Int64

Call a `MyTraderPolicyModel` like a function: the call `policy(s, b)` returns the signal of the policy
for own color `s` and bin `b`, Buy (`1`), Hold (`0`), or Sell (`-1`). The signal is the base-3 digit at
position `b + 4` of the rule number of the base rule that the policy gives the middle color `s`,
minus one.

### Arguments
- `policy::MyTraderPolicyModel`: the policy.
- `s::Int64`: the own color, a middle color from `-K + 1` to `K - 1`, with
  `K = div(policy.colors - 1, 2)`. A trader at either end of the ladder returns to color `0` and
  uses no signal.
- `b::Int64`: the bin, from `-4` to `4`.

### Returns
- `Int64`: the signal: `1` Buy, `0` Hold, or `-1` Sell.

### Throws
- `ArgumentError`: `s` is not a middle color, or `b` is outside `-4` to `4`.

### Example
```julia
policy = build(MyTraderPolicyModel, (colors = 5, rules = Dict(-1 => 6426, 0 => 6426, 1 => 6426)));
signal = policy(0, 3); # 1: rule 6426 signals Buy in bin 3
```
"""
function (policy::MyTraderPolicyModel)(s::Int64, b::Int64)::Int64

    # check the arguments -
    K = div(policy.colors - 1, 2) # the colors run from -K to K
    if (s < -K + 1 || s > K - 1)
        throw(ArgumentError("s must be a middle color from $(-K + 1) to $(K - 1)"))
    end
    if (b < -4 || b > 4)
        throw(ArgumentError("b must be between -4 and 4"))
    end

    # read the signal of the base rule of color s at bin b -
    return rulesignal(policy.rules[s], b)
end

"""
    policytraits(policy::MyTraderPolicyModel) -> NamedTuple

Return the four traits of a policy: the mean of each field of `ruletraits(...)` over the base rules
of the policy, one base rule for each middle color. The mean signal of a base rule is the mean of its
nine signals, the signal slope of a base rule is the least-squares slope of its nine signals against
the bin `b`, the Hold share of a base rule is the share of its nine signals that are Hold, and the
resting signal of a base rule is its signal at bin `0`.

### Arguments
- `policy::MyTraderPolicyModel`: the policy.

### Returns
- `NamedTuple`: the fields `meansignal`, the mean signal; `slope`, the signal slope; `holdshare`, the
  Hold share; and `rest`, the resting signal; each the mean over the base rules of the policy.

### Example
```julia
policy = build(MyTraderPolicyModel, (colors = 5, rules = Dict(-1 => 6426, 0 => 6426, 1 => 6426)));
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
        traits = ruletraits(policy.rules[s])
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
bin from `-4` to `4`, in that order, using one `rand(rng)` call per bin: with chances `p(Sell)`,
`p(Hold)`, and `p(Buy)` for the bin, a draw `u` gives Sell if `u < p(Sell)`, Hold if
`u < p(Sell) + p(Hold)`, and Buy otherwise. The nine signals make the rule number.

### Arguments
- `rng::AbstractRNG`: the random number generator.
- `mix::MyEntryMixModel`: the entry mix.
- `s::Int64`: the middle color, from `-K + 1` to `K - 1`, with `K = div(mix.colors - 1, 2)`.

### Returns
- `Int64`: the rule number of the drawn base rule, from `0` to `19682`.

### Throws
- `ArgumentError`: `s` is not a middle color.

### Example
```julia
mix = build(MyEntryMixModel, (colors = 5, lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0));
rule = drawrule(Xoshiro(1), mix, 0);
```
"""
function drawrule(rng::AbstractRNG, mix::MyEntryMixModel, s::Int64)::Int64

    # check that s is a middle color -
    K = div(mix.colors - 1, 2) # the colors run from -K to K
    if (s < -K + 1 || s > K - 1)
        throw(ArgumentError("s must be a middle color from $(-K + 1) to $(K - 1)"))
    end

    # draw one signal for each bin, from bin -4 to bin 4 -
    signals = zeros(Int64, 9)
    for j in 1:9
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
mix = build(MyEntryMixModel, (colors = 5, lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0));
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

    return build(MyTraderPolicyModel, (colors = mix.colors, rules = rules))
end
