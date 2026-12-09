# ------------------------------------------------------------------------------------------------ #
# Types.jl
#
# The types of the trader policy and of the entry mix. Each type is a mutable struct with an empty
# constructor; the `build(...)` methods in Factory.jl fill the fields in and check the settings.
#
# Public types:
#
#   MyTraderPolicyModel     the policy of a trader: one base rule for each middle color
#   MyEntryMixModel         the distribution from which a new trader draws its base rules
# ------------------------------------------------------------------------------------------------ #

"""
    mutable struct MyTraderPolicyModel

The policy of a trader in the social-graph market. Each trader has a hidden color from `-K`, the
Sell end, to `K`, the Buy end, with `K = div(colors - 1, 2)`. In each step, the trader reads a bin
from `-4` to `4` from the traders it follows, and the policy gives a signal, Buy (`1`), Hold (`0`),
or Sell (`-1`), from the trader's own middle color and that bin. The policy stores one base rule
for each middle color `-K + 1` to `K - 1`: the base-3 digit of the rule number at position `b + 4`,
minus one, is the signal for bin `b`. The ladder then adds the signal to the color, and a trader at
either end returns to the middle color `0`. Call an instance `policy` like a function,
`policy(s, b)`, to get the signal for own color `s` and bin `b`.

### Fields
- `colors::Int64`: the number of colors, an odd number at least `3`.
- `rules::Dict{Int64, Int64}`: middle color `s` => the rule number of the base rule that gives its
  signals, from `0` to `3^9 - 1`.
- `table::Matrix{Int64}`: the next color from the policy and the ladder, of size `colors × 9`. Row
  `s + K + 1` holds own color `s`, and column `b + 5` holds bin `b`. The table is filled when the
  policy is built, so build a new policy to change a base rule.

### How to create one
Call `build(MyTraderPolicyModel, (colors = 5, rules = Dict(-1 => 6426, 0 => 6426, 1 => 6426)))`,
defined in Factory.jl.
"""
mutable struct MyTraderPolicyModel

    # data -
    colors::Int64 # the number of colors
    rules::Dict{Int64, Int64} # middle color => the rule number of its base rule
    table::Matrix{Int64} # the next color from the policy and the ladder: own color (row) and bin (column)

    # empty constructor: new() makes a policy with no fields set; build(...) in Factory.jl fills them in -
    MyTraderPolicyModel() = new()
end

"""
    mutable struct MyEntryMixModel

The distribution from which a new trader draws its base rules. For middle color `s` and bin `b`,
the chance of signal `a` is proportional to `exp(h_s ⋅ a + J_s ⋅ (b / 4) ⋅ a - μ_s ⋅ |a|)`, where
`h_s` is the lean (a positive value favors Buy), `J_s` is the conformity (a positive value favors
the signal that has the sign of the bin), and `μ_s` is the Hold preference of middle color `s`.

### Fields
- `colors::Int64`: the number of colors, an odd number at least `3`.
- `lean::Dict{Int64, Float64}`: middle color `s` => the lean `h_s`.
- `conformity::Dict{Int64, Float64}`: middle color `s` => the conformity `J_s`.
- `hold::Dict{Int64, Float64}`: middle color `s` => the Hold preference `μ_s`.
- `pricesensitive::Float64`: the chance, from `0` to `1`, that a new trader is price-sensitive.
- `chances::Array{Float64, 3}`: the chance of each signal, of size `(colors - 2) × 9 × 3`. Index
  `s + K` holds middle color `s`, index `b + 5` holds bin `b`, and index `a + 2` holds signal `a`.

### How to create one
Call `build(MyEntryMixModel, (colors = 5, lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0))`,
defined in Factory.jl.
"""
mutable struct MyEntryMixModel

    # data -
    colors::Int64 # the number of colors
    lean::Dict{Int64, Float64} # middle color => the lean h_s
    conformity::Dict{Int64, Float64} # middle color => the conformity J_s
    hold::Dict{Int64, Float64} # middle color => the Hold preference μ_s
    pricesensitive::Float64 # the chance that a new trader is price-sensitive
    chances::Array{Float64, 3} # the chance of each signal: middle color, bin, signal

    # empty constructor: new() makes a mix with no fields set; build(...) in Factory.jl fills them in -
    MyEntryMixModel() = new()
end
