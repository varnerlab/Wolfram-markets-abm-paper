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
#   ruletraits(rule)        the lean, conformity, hold share, and rest signal of a base rule
#
# Private helpers (a leading underscore marks a name that callers should not use):
#
#   _NRULES                 the number of base rules, 3^9 = 19683
#   _buildruletable()       builds the table of all signals of all base rules
#   _RULETABLE              that table: one row per rule number, one column per bin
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

Return four summaries of the base rule with rule number `rule`. Write `a_b` for the signal at
bin `b`.

### Arguments
- `rule::Int64`: the rule number, from `0` to `19682`.

### Returns
- `NamedTuple`: the fields `lean`, the mean of the nine signals `a_b`; `conformity`, the sum of
  `b * a_b` over the nine bins, divided by `60`; `hold`, the share of the nine signals that are
  Hold (`0`); and `rest`, the signal `a_0` at bin `0`.

### Throws
- `ArgumentError`: `rule` is outside `0` to `19682`.

### Example
```julia
ruletraits(19305).conformity   # 0.3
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

    return (lean = total / 9, conformity = weighted / 60, hold = holds / 9, rest = signals[5])
end
