# ------------------------------------------------------------------------------------------------ #
# Simulate.jl
#
# Runs of the market. A run calls step! once for each step, and records what happened: one row per
# step, the number of social players at each color after each step, snapshots of every seat at
# chosen steps, and one row for each player who leaves. A run continues from the step count of the
# market, so a study can run a market, change its entry mix, and run it again. A social player is
# the player in a seat with market.pricesensitive[i] == false.
#
# Public functions:
#
#   simulate(market, number_of_steps; panicgroup, panicsteps, snapshots)   runs the market and records each step
#   setentrymix!(market, mix)                       replaces the entry mix, from which the new players draw
#   traderpolicy(market, i)                         the policy of the player in seat i
#
# Private helpers:
#
#   _countseats(market)                             the price-sensitive players, and the players who can buy and sell
#   _traitmeans(market)                             the mean lean, conformity, and Hold share of the social players
#   _snapshot(market, t)                            copies of the state of every seat at the end of step t
#   _leaverframe(leaverlog)                         the leaver log of a run as a DataFrame with typed columns
# ------------------------------------------------------------------------------------------------ #

"""
    _countseats(market::MySocialMarketModel) -> NamedTuple

Count the players of the market at the end of a step, after new players have taken the seats of the players
who left, with one pass over the seats in seat order. The function counts the players whose cash covers one
share at the dealer's price `P = dealerprice(market.dealer)`, the players who own at least one share, and the
price-sensitive players. The function does not allocate. This helper is private to `simulate(...)`.

### Arguments
- `market::MySocialMarketModel`: the market; the function does not change it.

### Returns
- `NamedTuple`: the fields `pricesensitive`, the number of price-sensitive players; `canbuy`, the number of
  all players, social or price-sensitive, whose cash is at or above the price `P`; and `cansell`, the number
  of all players who own at least one share.

### Example
```julia
# market comes from build(MySocialMarketModel, ...), after a step
counts = SocialGraphMarkets._countseats(market);
counts.canbuy / length(market.cash)   # the share of the players who can buy one share
```
"""
function _countseats(market::MySocialMarketModel)::NamedTuple

    # initialize -
    N = length(market.cash) # the number of seats
    price = dealerprice(market.dealer) # the dealer's price at the end of the step
    pricesensitive = 0 # the price-sensitive players
    canbuy = 0 # the players whose cash covers one share at the dealer's price
    cansell = 0 # the players who own at least one share

    # go through the seats in seat order: can each player back a Buy order, and can it back a Sell order? -
    for i in 1:N
        if (market.cash[i] >= price)
            canbuy += 1
        end
        if (market.holdings[i] >= 1)
            cansell += 1
        end
        if (market.pricesensitive[i] == true)
            pricesensitive += 1
        end
    end

    # return the counts -
    return (pricesensitive = pricesensitive, canbuy = canbuy, cansell = cansell)
end

"""
    _traitmeans(market::MySocialMarketModel) -> NamedTuple

Return the mean lean, the mean conformity, and the mean Hold share of the policies of the social players of
the market, the players in the seats with `market.pricesensitive[i] == false`. The traits of the policy of
the player in seat `i` come from `_seattraits(market, i)`: each trait is the mean, over the base rules of
that player, of the trait that `ruletraits(...)` returns. In a market with no social player, the three means
are `0.0`. The function makes one pass over the seats and does not allocate. This helper is private to
`simulate(...)`.

### Arguments
- `market::MySocialMarketModel`: the market; the function does not change it.

### Returns
- `NamedTuple`: the fields `lean`, `conformity`, and `hold`, each a `Float64`.

### Example
```julia
# market comes from build(MySocialMarketModel, ...)
SocialGraphMarkets._traitmeans(market).lean   # the mean lean of the policies of the social players
```
"""
function _traitmeans(market::MySocialMarketModel)::NamedTuple

    # initialize -
    N = length(market.cash) # the number of seats
    social = 0 # the social players
    lean = 0.0 # the sum of the lean over the social players
    conformity = 0.0 # the sum of the conformity over the social players
    hold = 0.0 # the sum of the Hold share over the social players

    # add up the traits of the policy of each social player, in seat order -
    for i in 1:N
        if (market.pricesensitive[i] == false)
            traits = _seattraits(market, i)
            social += 1
            lean += traits.lean
            conformity += traits.conformity
            hold += traits.hold
        end
    end

    # with no social player, every mean is 0.0 -
    if (social == 0)
        return (lean = 0.0, conformity = 0.0, hold = 0.0)
    end

    # divide by the number of social players, to get the means -
    return (lean = lean / social, conformity = conformity / social, hold = hold / social)
end

"""
    _snapshot(market::MySocialMarketModel, t::Int64) -> NamedTuple

Return a snapshot of every seat of the market at the end of step `t`. The arrays of the snapshot are new
arrays, filled at the end of step `t`, so the later steps of a run do not change them. This helper is
private to `simulate(...)`.

### Arguments
- `market::MySocialMarketModel`: the market; the function does not change it.
- `t::Int64`: the step at whose end the snapshot is taken.

### Returns
- `NamedTuple`: the fields
    - `step`: the step `t`.
    - `colors`: a copy of `market.colors`, the hidden color of the player in each seat.
    - `cash`: a copy of `market.cash`, the cash of the player in each seat.
    - `holdings`: a copy of `market.holdings`, the shares that the player in each seat owns.
    - `age`: the number of steps since the player in each seat entered, `t - market.born[i]` for seat `i`.
    - `rules`: a copy of the matrix `market.rules`, the base rules of the player in each seat.
    - `pricesensitive`: a copy of `market.pricesensitive`, whether the player in each seat is price-sensitive.

### Example
```julia
# market comes from build(MySocialMarketModel, ...), after 150 steps
snapshot = SocialGraphMarkets._snapshot(market, 150);
snapshot.age   # the number of steps since each player entered
```
"""
function _snapshot(market::MySocialMarketModel, t::Int64)::NamedTuple

    # the age of each player: the steps since it entered -
    N = length(market.born) # the number of seats
    age = zeros(Int64, N)
    for i in 1:N
        age[i] = t - market.born[i]
    end

    # copy the state of every seat, so that the later steps of the run do not change the snapshot -
    return (step = t, colors = copy(market.colors), cash = copy(market.cash), holdings = copy(market.holdings),
        age = age, rules = copy(market.rules), pricesensitive = copy(market.pricesensitive))
end

"""
    _leaverframe(leaverlog::Vector{NamedTuple}) -> DataFrame

Turn the leaver log of a run into a DataFrame with one row per leaver, in the order of the log. Each row of
the log is a NamedTuple that `step!(...)` appends for a player who leaves. The DataFrame has ten columns with
fixed types: `step`, `seat`, and `age` as `Int64`; `pricesensitive` as `Bool`; `lean`, `conformity`, `hold`,
`rest`, and `cash` as `Float64`; and `holdings` as `Int64`. A log with no row gives an empty DataFrame with
the same ten columns. This helper is private to `simulate(...)`.

### Arguments
- `leaverlog::Vector{NamedTuple}`: the leaver log, one row per leaver.

### Returns
- `DataFrame`: one row per leaver, with the ten columns.

### Example
```julia
# market comes from build(MySocialMarketModel, ...) with exitrule = ExitWhenEmpty()
leaverlog = NamedTuple[];
step!(market, 1; leaverlog = leaverlog);
leavers = SocialGraphMarkets._leaverframe(leaverlog);
```
"""
function _leaverframe(leaverlog::Vector{NamedTuple})::DataFrame

    # initialize: one typed vector per column -
    L = length(leaverlog) # the number of leavers
    step = zeros(Int64, L)
    seat = zeros(Int64, L)
    age = zeros(Int64, L)
    pricesensitive = fill(false, L)
    lean = zeros(Float64, L)
    conformity = zeros(Float64, L)
    hold = zeros(Float64, L)
    rest = zeros(Float64, L)
    cash = zeros(Float64, L)
    holdings = zeros(Int64, L)

    # copy each row of the log into the columns -
    for r in 1:L
        row = leaverlog[r]
        step[r] = row.step
        seat[r] = row.seat
        age[r] = row.age
        pricesensitive[r] = row.pricesensitive
        lean[r] = row.lean
        conformity[r] = row.conformity
        hold[r] = row.hold
        rest[r] = row.rest
        cash[r] = row.cash
        holdings[r] = row.holdings
    end

    # build the DataFrame from the columns, in the order of the fields of the log -
    return DataFrame(step = step, seat = seat, age = age, pricesensitive = pricesensitive, lean = lean,
        conformity = conformity, hold = hold, rest = rest, cash = cash, holdings = holdings)
end

"""
    simulate(market::MySocialMarketModel, number_of_steps::Int64; panicgroup::Vector{Int64} = Int64[],
        panicsteps::UnitRange{Int64} = 1:0, snapshots::Vector{Int64} = Int64[]) -> NamedTuple

Run the market for `number_of_steps` more steps with `step!(...)`, and record each step. The run continues
from the step count of the market: it runs the steps `market.steps + 1` to `market.steps + number_of_steps`,
and then adds `number_of_steps` to `market.steps`. A study can therefore run a market, change it, for
example with a new entry mix from `setentrymix!(...)`, and run it again, with the step numbers counted from
the first run. The panic steps `panicsteps` and the snapshot steps `snapshots` are step numbers in the same
count.

A player is social or price-sensitive. A social player, the player in a seat with
`market.pricesensitive[i] == false`, reads the intentions of the traders its seat follows; a
price-sensitive player reads the dealer's price. In the steps inside `panicsteps`, the players in the seats
of `panicgroup` intend to sell, whether social or price-sensitive. In every other step, the function passes
no panic group to `step!(...)`. A run with an empty panic group, or with no panic step inside the run, is
the same run as one without a panic.

The record measures each step at two moments. The Buy share, the Sell share, and the color counts, the
number of social players at each color, describe the players who held the seats during the step. The
function `step!(...)` takes these counts after it stores the intentions of the step and before any player
leaves, so a player who sells its last share and then leaves in that step still counts. The trait means are
the mean lean, the mean conformity, and the mean Hold share of the policies of the social players. The trait
means, the share of the players who can buy, the share of the players who can sell, and the number of
price-sensitive players describe the market at the end of the step, after new players have taken the seats
of the players who left. The base rules in the seats change only when a new player takes the seat of a
player who leaves, so the function computes the trait means at the first step of the run and in each step
in which a player left, and keeps the means of the step before in every other step. A run stores nothing per
seat in each step: the state of every seat is kept only in the snapshots.

### Arguments
- `market::MySocialMarketModel`: the market; the run changes it.
- `number_of_steps::Int64`: the number of steps to run, `0` or more.
- `panicgroup::Vector{Int64}`: the seats whose players intend to sell in the panic steps (keyword argument;
  default none).
- `panicsteps::UnitRange{Int64}`: the panic steps, e.g., `201:250` (keyword argument; default none).
- `snapshots::Vector{Int64}`: the steps at whose end the function takes a snapshot of every seat (keyword
  argument; default none). A step outside the run takes no snapshot.

### Returns
- `NamedTuple`: the fields
    - `record::DataFrame`: one row per step of the run, with the columns
        - `step`: the step number.
        - `price`: the dealer's price after the fills of the step.
        - `buyshare` and `sellshare`: the share of the social players during the step who are at the Buy end
          or at the Sell end of the ladder, the social players who intend to buy or to sell in the step.
          Both shares come from the color counts of the step, before any player leaves.
        - `buys`, `sells`, `matched`, `dealer`, `filled`, `canceled`, `rejected`, `buyqueue`, `sellqueue`, and
          `left`: the counts of the step that `step!(...)` returns.
        - `canbuy`: the share of all players at the end of the step, social or price-sensitive, whose cash is
          at or above the dealer's price.
        - `cansell`: the share of all players at the end of the step who own at least one share.
        - `pricesensitive`: the number of price-sensitive players at the end of the step.
        - `meanlean`, `meanconformity`, and `meanhold`: the trait means at the end of the step, the mean, over
          the social players, of the lean, the conformity, and the Hold share of the policy of each player.
          The traits of a policy are the means, over its base rules, of the traits that `ruletraits(...)`
          returns.

      With no social player, the two shares and the three trait means are `0.0`. The step, the counts, and
      `pricesensitive` are `Int64` columns, and the price, the shares, and the trait means are `Float64`
      columns.
    - `colorcounts::Matrix{Int64}`: row `k` and column `s + K + 1`, with the colors running from `-K`, the
      Sell end, to `K`, the Buy end, and `K = div(market.number_of_colors - 1, 2)`: the number of social
      players at color `s` during the `k`-th step of the run, counted before any player leaves.
    - `snapshots::Vector{NamedTuple}`: one snapshot for each step in `snapshots` that the run reaches, in the
      order of the steps, with the fields `step`, `colors`, `cash`, `holdings`, `age` (the number of steps
      since the player in each seat entered), `rules`, and `pricesensitive`. The arrays of a snapshot are new
      arrays, filled at the end of that step, so the later steps of the run do not change them.
    - `leavers::DataFrame`: one row per player who left during the run, with the columns of the leaver log of
      `step!(...)`: `step`, `seat`, `age`, `pricesensitive`, `lean`, `conformity`, `hold`, `rest`, `cash`, and
      `holdings`. A run in which no player leaves gives an empty DataFrame with the same ten columns.

### Throws
- `ArgumentError`: the number of steps `number_of_steps` is negative, or a seat of `panicgroup` is outside
  `1` to the number of seats.

### Example
```julia
# market comes from build(MySocialMarketModel, ...)
run = simulate(market, 400; panicgroup = [3, 7, 12], panicsteps = 201:250, snapshots = [200, 400]);
run.record.price   # the dealer's price after each step
more = simulate(market, 100);   # the steps 401 to 500
```
"""
function simulate(market::MySocialMarketModel, number_of_steps::Int64; panicgroup::Vector{Int64} = Int64[],
    panicsteps::UnitRange{Int64} = 1:0, snapshots::Vector{Int64} = Int64[])::NamedTuple

    # initialize -
    N = length(market.cash) # the number of seats
    K = div(market.number_of_colors - 1, 2) # the colors run from -K, the Sell end, to K, the Buy end
    firststep = market.steps + 1 # the run continues from the last step of the market
    laststep = market.steps + number_of_steps # the last step of the run

    # check the arguments: a run has zero or more steps, and the panic group holds seats of the market -
    if (number_of_steps < 0)
        throw(ArgumentError("number_of_steps must be zero or positive, but it is $(number_of_steps)"))
    end
    for i in panicgroup
        if (i < 1 || i > N)
            throw(ArgumentError("seat $(i) of the panic group is not in the market, which has $(N) seats"))
        end
    end

    # the panic group, built once: true for each seat whose player sells in a panic step -
    panic = falses(N)
    for i in panicgroup
        panic[i] = true
    end

    # the steps that take a snapshot: entry k is true when step firststep + k - 1 is in snapshots -
    takesnapshot = falses(number_of_steps)
    for s in snapshots
        if (s >= firststep && s <= laststep) # a step outside the run takes no snapshot
            takesnapshot[s - firststep + 1] = true
        end
    end

    # one vector per column of the record, in the order of the columns of the record -
    columns = (step = zeros(Int64, number_of_steps), price = zeros(Float64, number_of_steps),
        buyshare = zeros(Float64, number_of_steps), sellshare = zeros(Float64, number_of_steps),
        buys = zeros(Int64, number_of_steps), sells = zeros(Int64, number_of_steps),
        matched = zeros(Int64, number_of_steps), dealer = zeros(Int64, number_of_steps),
        filled = zeros(Int64, number_of_steps), canceled = zeros(Int64, number_of_steps),
        rejected = zeros(Int64, number_of_steps), buyqueue = zeros(Int64, number_of_steps),
        sellqueue = zeros(Int64, number_of_steps), left = zeros(Int64, number_of_steps),
        canbuy = zeros(Float64, number_of_steps), cansell = zeros(Float64, number_of_steps),
        pricesensitive = zeros(Int64, number_of_steps), meanlean = zeros(Float64, number_of_steps),
        meanconformity = zeros(Float64, number_of_steps), meanhold = zeros(Float64, number_of_steps))
    colorcounts = zeros(Int64, number_of_steps, market.number_of_colors) # row k: the social players at each color
    colorcount = zeros(Int64, market.number_of_colors) # the buffer that step!(...) fills in each step
    taken = NamedTuple[] # the snapshots of the run
    leaverlog = NamedTuple[] # one row for each player who leaves; step!(...) appends the rows
    means = (lean = 0.0, conformity = 0.0, hold = 0.0) # the trait means of the social players

    # run the steps -
    for k in 1:number_of_steps
        t = firststep + k - 1 # the step number, counted from the first run of the market

        # 1. the panic group sells only in the panic steps; every other step gets no panic group -
        group = nothing
        if (t in panicsteps)
            group = panic
        end

        # 2. one step of the market, which appends a row to the leaver log for each player who leaves, and fills
        # the buffer with the social players at each color before any player leaves -
        result = step!(market, t; panic = group, leaverlog = leaverlog, colorcount = colorcount)

        # 3. the counts of the step that step!(...) returns -
        columns.step[k] = t
        columns.price[k] = result.price
        columns.buys[k] = result.buys
        columns.sells[k] = result.sells
        columns.matched[k] = result.matched
        columns.dealer[k] = result.dealer
        columns.filled[k] = result.filled
        columns.canceled[k] = result.canceled
        columns.rejected[k] = result.rejected
        columns.buyqueue[k] = result.buyqueue
        columns.sellqueue[k] = result.sellqueue
        columns.left[k] = result.left

        # 4. the players who held the seats during the step: copy the buffer into row k of the color counts -
        social = 0 # the social players during the step
        for c in 1:market.number_of_colors
            colorcounts[k, c] = colorcount[c]
            social += colorcount[c]
        end

        # the Buy share and the Sell share: the Buy end K is entry 2K + 1 of the buffer, and the Sell end -K is entry 1 -
        if (social > 0)
            columns.buyshare[k] = colorcount[2 * K + 1] / social
            columns.sellshare[k] = colorcount[1] / social
        else # no social player: the two shares are 0.0
            columns.buyshare[k] = 0.0
            columns.sellshare[k] = 0.0
        end

        # 5. the market at the end of the step, after new players are seated: the budgets and the price-sensitive players -
        counts = _countseats(market)
        columns.canbuy[k] = counts.canbuy / N
        columns.cansell[k] = counts.cansell / N
        columns.pricesensitive[k] = counts.pricesensitive

        # 6. the trait means change only when a player leaves: compute them at the first step and after a leaver -
        if (k == 1 || result.left > 0)
            means = _traitmeans(market)
        end
        columns.meanlean[k] = means.lean
        columns.meanconformity[k] = means.conformity
        columns.meanhold[k] = means.hold

        # 7. a snapshot of every seat at the chosen steps -
        if (takesnapshot[k] == true)
            push!(taken, _snapshot(market, t))
        end
    end

    # the run adds number_of_steps steps to the step count of the market -
    market.steps = laststep

    # build the record from its columns, which the record keeps without a copy, and the table of the leavers -
    record = DataFrame(columns; copycols = false)
    leavers = _leaverframe(leaverlog)

    # return the record, the color counts, the snapshots, and the leavers -
    return (record = record, colorcounts = colorcounts, snapshots = taken, leavers = leavers)
end

"""
    setentrymix!(market::MySocialMarketModel, mix::MyEntryMixModel) -> MySocialMarketModel

Replace the entry mix of the market, `market.entrymix`, with `mix`. The entry mix is the distribution from
which a new player draws whether it is price-sensitive and its base rules. The players already in the seats
keep their base rules, and every player who enters from the next step on draws from `mix`. A study uses this
function between two runs of `simulate(...)`, to change the mix of the players who enter an open market.

### Arguments
- `market::MySocialMarketModel`: the market; the function changes `market.entrymix`.
- `mix::MyEntryMixModel`: the new entry mix, with the same number of colors as the market.

### Returns
- `MySocialMarketModel`: the same market, with the new entry mix.

### Throws
- `ArgumentError`: the entry mix `mix` has a different number of colors from the market.

### Example
```julia
# market comes from build(MySocialMarketModel, ...) with 5 colors and an open exit rule
mix = build(MyEntryMixModel, (colors = 5, lean = -1.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0));
setentrymix!(market, mix);   # the players who enter from now on lean toward Sell
```
"""
function setentrymix!(market::MySocialMarketModel, mix::MyEntryMixModel)::MySocialMarketModel

    # check that the mix draws base rules for the middle colors of this market -
    if (mix.colors != market.number_of_colors)
        throw(ArgumentError("the entry mix has $(mix.colors) colors, but the market has $(market.number_of_colors)"))
    end

    # replace the entry mix -
    market.entrymix = mix

    # return the market -
    return market
end

"""
    traderpolicy(market::MySocialMarketModel, i::Int64) -> MyTraderPolicyModel

Return the policy of the player in seat `i`, built from row `i` of `market.rules`. With the colors running
from `-K` to `K` and `K = div(market.number_of_colors - 1, 2)`, the base rule of the policy for middle color
`s` is the rule number `market.rules[i, s + K]`. A price-sensitive player has base rules too, which a step
does not use, and the function returns them as a policy. The policy is a new object: a change to the policy
does not change the market.

### Arguments
- `market::MySocialMarketModel`: the market; the function does not change it.
- `i::Int64`: the seat, from `1` to the number of seats.

### Returns
- `MyTraderPolicyModel`: the policy of the player in seat `i`.

### Throws
- `ArgumentError`: the seat `i` is outside `1` to the number of seats.

### Example
```julia
# market comes from build(MySocialMarketModel, ...) with 5 colors
policy = traderpolicy(market, 7);
policytraits(policy).lean   # the mean lean of the base rules of the player in seat 7
```
"""
function traderpolicy(market::MySocialMarketModel, i::Int64)::MyTraderPolicyModel

    # check the seat -
    N = size(market.rules, 1) # the number of seats
    if (i < 1 || i > N)
        throw(ArgumentError("seat $(i) is not in the market, which has $(N) seats"))
    end

    # read the base rule of each middle color from row i; column s + K holds middle color s -
    K = div(market.number_of_colors - 1, 2) # the colors run from -K to K
    rules = Dict{Int64, Int64}()
    for s in (-K + 1):(K - 1)
        rules[s] = market.rules[i, s + K]
    end

    # build the policy from the base rules -
    return build(MyTraderPolicyModel, (colors = market.number_of_colors, rules = rules))
end
