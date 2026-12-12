# ------------------------------------------------------------------------------------------------ #
# Simulate.jl
#
# Runs of the market. A run calls step! once for each step, and records what happened: one row per
# step, the number of social players at each color during each step (counted before any player
# leaves), snapshots of every seat at the end of chosen steps (after new players are seated), and one
# row for each player who leaves. A run continues from the step count of the
# market, so a study can run a market, change its entry mix, and run it again. A social player is
# the player in a seat with market.pricesensitive[i] == false.
#
# Public functions:
#
#   simulate(market, number_of_steps; panicgroup, panicsteps, snapshots, leavers)   runs the market and records each step
#   setentrymix!(market, mix)                       replaces the entry mix, from which the new players draw
#   setstartingbudget!(market, cash, holdings)      replaces the cash and the shares with which a new player starts
#   binshares(market)                               the share of the social players at each bin
#   traderpolicy(market, i)                         the policy of the player in seat i
#
# Private helpers:
#
#   _countseats(market)                             the price-sensitive players, and the players who can buy and sell
#   _storetraits!(traits, market, i)                stores three traits of the policy of the player in seat i
#   _traitmeans(traits, market)                     the means, over the social players, of three traits of their policies
#   _snapshot(market, t)                            copies of the state of every seat at the end of step t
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
    _storetraits!(traits::Matrix{Float64}, market::MySocialMarketModel, i::Int64) -> Nothing

Store three traits of the policy of the player in seat `i` in row `i` of the matrix `traits`: the mean
signal in column `1`, the signal slope in column `2`, and the Hold share in column `3`. The three traits
come from `_seattraits(market, i)`, which computes them from the rule numbers in row `i` of `market.rules`.
The traits of a policy do not change while its player holds the seat, so `simulate(...)` calls this helper
once for every seat before its first step, and once more for a seat each time a new player takes that seat.
The matrix `traits` belongs to one call of `simulate(...)`; the market stores only the rule numbers. The
function does not allocate. This helper is private to `simulate(...)`.

### Arguments
- `traits::Matrix{Float64}`: the stored traits, with one row for each seat and three columns; the function
  changes row `i`.
- `market::MySocialMarketModel`: the market; the function does not change it.
- `i::Int64`: the seat, from `1` to the number of seats.

### Returns
- `nothing`.

### Example
```julia
# market comes from build(MySocialMarketModel, ...)
traits = zeros(Float64, length(market.cash), 3);
SocialGraphMarkets._storetraits!(traits, market, 7);
traits[7, 1]   # the mean signal of the policy of the player in seat 7
```
"""
function _storetraits!(traits::Matrix{Float64}, market::MySocialMarketModel, i::Int64)::Nothing

    # the traits of the policy of the player in seat i, computed from the rule numbers of that player -
    seattraits = _seattraits(market, i)

    # row i: the mean signal, the signal slope, and the Hold share -
    traits[i, 1] = seattraits.meansignal
    traits[i, 2] = seattraits.slope
    traits[i, 3] = seattraits.holdshare

    # return nothing: the function changes the matrix in place -
    return nothing
end

"""
    _traitmeans(traits::Matrix{Float64}, market::MySocialMarketModel) -> NamedTuple

Return the trait means of the market: the means, over the social players of the market, of the mean
signal, the signal slope, and the Hold share of the policy of each player. The social players are the
players in the seats with `market.pricesensitive[i] == false`. The mean signal of a base rule is the mean of
its signals, the signal slope of a base rule is the least-squares slope of its signals against the
bin `b`, and the Hold share of a base rule is the share of its signals that are Hold. The traits of the
policy of the player in seat `i` are read from row `i` of the matrix `traits`, where
`_storetraits!(traits, market, i)` stored the three values that `_seattraits(market, i)` returns: each trait
is the mean, over the base rules of that player, of the trait that `ruletraits(...)` returns. Row `i` of the
matrix `traits` must hold the traits of the player who is in seat `i` now. In a market with no social
player, the three trait means are `0.0`. The function makes one pass over the seats, in seat order, and does
not allocate. This helper is private to `simulate(...)`.

### Arguments
- `traits::Matrix{Float64}`: the stored traits, with one row for each seat; column `1` holds the mean signal,
  column `2` the signal slope, and column `3` the Hold share; the function does not change it.
- `market::MySocialMarketModel`: the market; the function does not change it.

### Returns
- `NamedTuple`: the fields `meansignal`, the mean of the mean signal; `slope`, the mean of the signal slope;
  and `holdshare`, the mean of the Hold share; each a `Float64` and each a mean over the social players.

### Example
```julia
# market comes from build(MySocialMarketModel, ...)
traits = zeros(Float64, length(market.cash), 3);
for i in 1:length(market.cash)
    SocialGraphMarkets._storetraits!(traits, market, i)
end
SocialGraphMarkets._traitmeans(traits, market).meansignal   # the mean, over the social players, of the mean signal of each policy
```
"""
function _traitmeans(traits::Matrix{Float64}, market::MySocialMarketModel)::NamedTuple

    # initialize -
    N = length(market.cash) # the number of seats
    social = 0 # the social players
    meansignal = 0.0 # the sum of the mean signal over the social players
    slope = 0.0 # the sum of the signal slope over the social players
    holdshare = 0.0 # the sum of the Hold share over the social players

    # add up the stored traits of the policy of each social player, in seat order -
    for i in 1:N
        if (market.pricesensitive[i] == false)
            social += 1
            meansignal += traits[i, 1]
            slope += traits[i, 2]
            holdshare += traits[i, 3]
        end
    end

    # with no social player, every mean is 0.0 -
    if (social == 0)
        return (meansignal = 0.0, slope = 0.0, holdshare = 0.0)
    end

    # divide by the number of social players, to get the means -
    return (meansignal = meansignal / social, slope = slope / social, holdshare = holdshare / social)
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
    - `colors`: a copy of `market.colors`, the color of the player in each seat.
    - `cash`: a copy of `market.cash`, the cash of the player in each seat.
    - `holdings`: a copy of `market.holdings`, the shares that the player in each seat owns.
    - `age`: the number of steps since the player in each seat entered, `t - market.born[i]` for seat `i`.
    - `rules`: a copy of the matrix `market.rules`, the base rules of the player in each seat. A rule number
      means a base rule only together with the number of bins and the largest step, and the snapshot holds
      neither, so the reader of a snapshot, or of a run saved with `saverun(...)`, needs the number of bins
      `market.number_of_bins` and the largest step `market.maxstep` of the market that made the run.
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
    simulate(market::MySocialMarketModel, number_of_steps::Int64; panicgroup::AbstractVector{Int64} = Int64[],
        panicsteps::AbstractVector{Int64} = 1:0, snapshots::AbstractVector{Int64} = Int64[],
        leavers::Bool = true) -> NamedTuple

Run the market for `number_of_steps` more steps with `step!(...)`, and record each step. The run continues
from the step count of the market: it runs the steps `market.steps + 1` to `market.steps + number_of_steps`.
Each call of `step!(...)` sets `market.steps` to its own step number, so after the run `market.steps` is the
last step of the run, and a run that stops early, for example with Ctrl-C, leaves `market.steps` at the last
step that finished. A study can therefore run a market, change it, for example with a new entry mix from
`setentrymix!(...)`, and run it again, with the step numbers counted from the first run. The panic steps
`panicsteps` and the snapshot steps `snapshots` are step numbers in the same count.

A player is social or price-sensitive. A social player, the player in a seat with
`market.pricesensitive[i] == false`, reads the traders its seat follows, their intentions or their colors,
as `market.reading` says; a price-sensitive player reads the dealer's price. In the steps inside
`panicsteps`, the players in the seats of `panicgroup` intend to sell, whether social or price-sensitive.
Under the fill rules `LimitPriceFill(tolerance)` and `ChanceFill(chance)`, a Buy order of a player of the
panic group that waits in the buy queue is canceled in a panic step, so that the player can place a Sell
order. In every other step, the function passes no panic group to `step!(...)`. A run with an empty panic
group, or with no panic step inside the run, is the same run as one without a panic. A run with a nonempty
panic group and no panic step inside the run has the record of a run without a panic, except the column
`panicsocial`, which counts the social players in the seats of the panic group in every step.

The columns of one row describe the market at two moments. The column `panicsocial`, the number of social
players in the seats of the panic group, the Buy share, the Sell share, and the color counts, the number of
social players at each color, describe the players who held the seats during the step, the players seated
at the end of the step before. The function counts `panicsocial` before it calls `step!(...)`, and the
function `step!(...)` takes the color counts after it stores the intentions of the step in
`market.lastorders` and the shown colors of the step in `market.lastcolors`, and before any player leaves,
so a player who sells its last share and then leaves in that step still counts. The trait means are the
means, over the social players, of the mean signal, the signal slope, and the Hold share of the policy of
each player. The mean signal of a base rule is the mean of its signals, the signal slope of a base rule is
the least-squares slope of its signals against the bin `b`, the Hold share of a base rule is the share of
its signals that are Hold, and each trait of a policy is the mean of that trait over the base rules of the
policy. The trait means, the share of the players who can buy, the share of the players who can sell, and
the number of price-sensitive players describe the market at the end of the step, after new players have
taken the seats of the players who left. The base rules in the seats change only when a new player takes
the seat of a player who leaves, so the function computes the trait means at the first step of the run and
in each step in which a player left, and keeps the means of the step before in every other step. A run
stores nothing per seat in each step: the state of every seat is kept only in the snapshots.

The leavers table holds one row of about 73 bytes for each player who leaves. Under the exit rule
`ExitWhenEmpty()` with an entry mix that leans toward Buy, thousands of players can leave in each step, and
the table of a long run can fill the memory of the computer. Turn the table off with `leavers = false` for
a run that does not need the players who leave one by one; the column `left` of the record still counts
them.

### Arguments
- `market::MySocialMarketModel`: the market; the run changes it.
- `number_of_steps::Int64`: the number of steps to run, `0` or more.
- `panicgroup::AbstractVector{Int64}`: the seats whose players intend to sell in the panic steps (keyword
  argument; default none), e.g., `[3, 7, 12]` or `1:10`. A seat listed twice counts once.
- `panicsteps::AbstractVector{Int64}`: the panic steps (keyword argument; default none), e.g., `201:250` or
  `[3]`.
- `snapshots::AbstractVector{Int64}`: the steps at whose end the function takes a snapshot of every seat
  (keyword argument; default none), e.g., `[200, 400]` or `1000:1000:16000`. A step outside the run takes
  no snapshot.
- `leavers::Bool`: whether to collect the leavers table (keyword argument; default `true`). With `false`,
  the returned table has the ten columns and no row.

### Returns
- `NamedTuple`: the fields
    - `record::DataFrame`: one row per step of the run, with the columns
        - `step`: the step number.
        - `price`: the dealer's price after the fills of the step.
        - `buyshare` and `sellshare`: the share of the social players during the step who are at the Buy end
          or at the Sell end of the ladder, the social players who intend to buy or to sell in the step.
          Both shares come from the color counts of the step, before any player leaves.
        - `buys`, `sells`, `matched`, `dealer`, `filled`, `canceled`, `rejected`, `buyqueue`, `sellqueue`, and
          `left`: the counts of the step that `step!(...)` returns. Under the fill rules
          `LimitPriceFill(tolerance)` and `ChanceFill(chance)`, a player has at most one order in the two
          queues, so `buyqueue` and `sellqueue` count the players whose orders wait at the end of the step.
        - `canbuy`: the share of all players at the end of the step, social or price-sensitive, whose cash is
          at or above the dealer's price.
        - `cansell`: the share of all players at the end of the step who own at least one share.
        - `pricesensitive`: the number of price-sensitive players at the end of the step.
        - `panicsocial`: the number of social players in the seats of the panic group during the step,
          counted before the step runs, in every step of the run, panic step or not; `0` with no panic
          group. In a panic step, every social player in a seat of the panic group is at the Sell end of the
          ladder.
        - `meansignal`, `meanslope`, and `meanholdshare`: the trait means at the end of the step, the mean,
          over the social players, of the mean signal, the signal slope, and the Hold share of the policy of
          each player. The traits of a policy are the means, over its base rules, of the traits that
          `ruletraits(...)` returns.

      With no social player, the two shares and the three trait means are `0.0`. The step, the counts,
      `pricesensitive`, and `panicsocial` are `Int64` columns, and the price, the shares, and the trait
      means are `Float64` columns.
    - `colorcounts::Matrix{Int64}`: row `k` and column `s + K + 1`, with the colors running from `-K`, the
      Sell end, to `K`, the Buy end, and `K = div(market.number_of_colors - 1, 2)`: the number of social
      players at color `s` during the `k`-th step of the run, counted before any player leaves.
    - `snapshots::Vector{NamedTuple}`: one snapshot for each step in `snapshots` that the run reaches, in the
      order of the steps, with the fields `step`, `colors`, `cash`, `holdings`, `age` (the number of steps
      since the player in each seat entered), `rules`, and `pricesensitive`. The arrays of a snapshot are new
      arrays, filled at the end of that step, so the later steps of the run do not change them.
    - `leavers::DataFrame`: one row per player who left during the run, with the columns of the leaver log of
      `step!(...)`: `step`, `seat`, `age`, `pricesensitive`, `meansignal`, `slope`, `holdshare`, `rest`,
      `cash`, and `holdings`. The columns `meansignal`, `slope`, `holdshare`, and `rest` hold the mean
      signal, the signal slope, the Hold share, and the resting signal (the signal at bin `0`) of the policy
      of the player who leaves. A run in which no player leaves, or a run with `leavers = false`, gives an
      empty DataFrame with the same ten typed columns.

### Throws
- `ArgumentError`: the number of steps `number_of_steps` is negative, a seat of `panicgroup` is outside `1`
  to the number of seats, or a rule number in `market.rules` is outside `0` to `market.powers[end] - 1`, for
  example a rule number written into `market.rules` for another number of bins or another largest step. The
  function finds each of these errors before the first step, so the market is unchanged when the function
  throws.

### Example
```julia
# market comes from build(MySocialMarketModel, ...)
run = simulate(market, 400; panicgroup = [3, 7, 12], panicsteps = 201:250, snapshots = [200, 400]);
run.record.price   # the dealer's price after each step
more = simulate(market, 100; leavers = false);   # the steps 401 to 500, without the leavers table
```
"""
function simulate(market::MySocialMarketModel, number_of_steps::Int64; panicgroup::AbstractVector{Int64} = Int64[],
    panicsteps::AbstractVector{Int64} = 1:0, snapshots::AbstractVector{Int64} = Int64[], leavers::Bool = true)::NamedTuple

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

    # the seats of the panic group, each once, in seat order -
    groupseats = Int64[]
    for i in 1:N
        if (panic[i] == true)
            push!(groupseats, i)
        end
    end

    # the panic steps of the run: entry k is true when step firststep + k - 1 is in panicsteps -
    inpanic = falses(number_of_steps)
    for s in panicsteps
        if (s >= firststep && s <= laststep) # a panic step outside the run changes nothing
            inpanic[s - firststep + 1] = true
        end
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
        pricesensitive = zeros(Int64, number_of_steps), panicsocial = zeros(Int64, number_of_steps),
        meansignal = zeros(Float64, number_of_steps), meanslope = zeros(Float64, number_of_steps),
        meanholdshare = zeros(Float64, number_of_steps))
    colorcounts = zeros(Int64, number_of_steps, market.number_of_colors) # row k: the social players at each color
    colorcount = zeros(Int64, market.number_of_colors) # the buffer that step!(...) fills in each step
    taken = NamedTuple[] # the snapshots of the run
    leaverlog = _leaverlog() # ten typed columns; step!(...) adds one entry to each column for each player who leaves
    means = (meansignal = 0.0, slope = 0.0, holdshare = 0.0) # the trait means of the social players

    # the traits of the policy of the player in each seat, computed once from the rule numbers of that player -
    traits = zeros(Float64, N, 3) # row i: the mean signal, the signal slope, and the Hold share of seat i
    for i in 1:N
        _storetraits!(traits, market, i)
    end

    # with leavers = false, step!(...) gets no log, and the leaver log stays empty -
    steplog = nothing
    if (leavers == true)
        steplog = leaverlog
    end

    # run the steps -
    for k in 1:number_of_steps
        t = firststep + k - 1 # the step number, counted from the first run of the market

        # 1. the social players in the seats of the panic group, counted before the step runs -
        panicsocial = 0
        for i in groupseats
            if (market.pricesensitive[i] == false)
                panicsocial += 1
            end
        end
        columns.panicsocial[k] = panicsocial

        # 2. the panic group sells only in the panic steps; every other step gets no panic group -
        group = nothing
        if (inpanic[k] == true)
            group = panic
        end

        # 3. one step of the market, which adds each player who leaves to the leaver log when a log is given, fills
        # the buffer with the social players at each color before any player leaves, and sets market.steps to t -
        result = step!(market, t; panic = group, leaverlog = steplog, colorcount = colorcount)

        # 4. the counts of the step that step!(...) returns -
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

        # 5. the players who held the seats during the step: copy the buffer into row k of the color counts -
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

        # 6. the market at the end of the step, after new players are seated: the budgets and the price-sensitive players -
        counts = _countseats(market)
        columns.canbuy[k] = counts.canbuy / N
        columns.cansell[k] = counts.cansell / N
        columns.pricesensitive[k] = counts.pricesensitive

        # 7. the trait means change only when a player leaves. A new player took seat i in this step when
        # market.born[i] == t: store the traits of the policy of that player -
        if (result.left > 0)
            for i in 1:N
                if (market.born[i] == t)
                    _storetraits!(traits, market, i)
                end
            end
        end

        # compute the trait means at the first step and after a leaver, from the stored traits -
        if (k == 1 || result.left > 0)
            means = _traitmeans(traits, market)
        end
        columns.meansignal[k] = means.meansignal
        columns.meanslope[k] = means.slope
        columns.meanholdshare[k] = means.holdshare

        # 8. a snapshot of every seat at the chosen steps -
        if (takesnapshot[k] == true)
            push!(taken, _snapshot(market, t))
        end
    end

    # build the record and the leavers table from their columns, which the tables keep without a copy -
    record = DataFrame(columns; copycols = false)
    leaverstable = DataFrame(leaverlog; copycols = false)

    # return the record, the color counts, the snapshots, and the leavers -
    return (record = record, colorcounts = colorcounts, snapshots = taken, leavers = leaverstable)
end

"""
    setentrymix!(market::MySocialMarketModel, mix::MyEntryMixModel) -> MySocialMarketModel

Replace the entry mix of the market, `market.entrymix`, with `mix`. The entry mix is the distribution from
which a new player draws whether it is price-sensitive and its base rules. The players already in the seats
keep their base rules, and every player who enters from the next step on draws from `mix`. A study uses this
function between two runs of `simulate(...)`, to change the mix of the players who enter an open market.

### Arguments
- `market::MySocialMarketModel`: the market; the function changes `market.entrymix`.
- `mix::MyEntryMixModel`: the new entry mix, with the same number of colors, the same number of bins, and
  the same largest step `maxstep` as the market.

### Returns
- `MySocialMarketModel`: the same market, with the new entry mix.

### Throws
- `ArgumentError`: the entry mix `mix` has a different number of colors, a different number of bins, or a
  different largest step from the market.

### Example
```julia
# market comes from build(MySocialMarketModel, ...) with 5 colors, 9 bins, the largest step 1, and an open exit rule
mix = build(MyEntryMixModel, (colors = 5, bins = 9, maxstep = 1, lean = -1.0, conformity = 0.0, hold = 0.0, pricesensitive = 0.0));
setentrymix!(market, mix);   # the players who enter from now on draw base rules with the lean h_s = -1, which favors Sell
```
"""
function setentrymix!(market::MySocialMarketModel, mix::MyEntryMixModel)::MySocialMarketModel

    # check that the mix draws base rules for the middle colors, the bins, and the largest step of this market -
    if (mix.colors != market.number_of_colors)
        throw(ArgumentError("the entry mix has $(mix.colors) colors, but the market has $(market.number_of_colors)"))
    end
    if (mix.bins != market.number_of_bins)
        throw(ArgumentError("the entry mix has $(mix.bins) bins, but the market has $(market.number_of_bins)"))
    end
    if (mix.maxstep != market.maxstep)
        throw(ArgumentError("the entry mix has the largest step $(mix.maxstep), but the market has the largest step $(market.maxstep)"))
    end

    # replace the entry mix -
    market.entrymix = mix

    # return the market -
    return market
end

"""
    setstartingbudget!(market::MySocialMarketModel, cash::Float64, holdings::Int64) -> MySocialMarketModel

Replace the starting cash, `market.startcash`, and the starting shares, `market.startholdings`, of the
market with `cash` and `holdings`. A new player starts with the starting cash and the starting shares. The
players already in the seats keep their cash and their shares, and every player who enters from the next step
on starts with the new values. A study uses this function between two runs of `simulate(...)`, to change the
budget of the players who enter an open market.

### Arguments
- `market::MySocialMarketModel`: the market; the function changes `market.startcash` and `market.startholdings`.
- `cash::Float64`: the starting cash of a new player, `0.0` or more and finite.
- `holdings::Int64`: the starting shares of a new player, `0` or more.

### Returns
- `MySocialMarketModel`: the same market, with the new starting budget.

### Throws
- `ArgumentError`: the cash `cash` is negative, infinite, or `NaN`, or the shares `holdings` are negative.

### Example
```julia
# market comes from build(MySocialMarketModel, ...) with an open exit rule
setstartingbudget!(market, 2000.0, 20);   # the players who enter from now on start with 2000.0 in cash and 20 shares
```
"""
function setstartingbudget!(market::MySocialMarketModel, cash::Float64, holdings::Int64)::MySocialMarketModel

    # check the cash; the form of the check makes NaN fail -
    if ((0.0 <= cash && cash < Inf) == false)
        throw(ArgumentError("the starting cash must be at least 0.0 and finite, but it is $(cash)"))
    end

    # check the shares -
    if (holdings < 0)
        throw(ArgumentError("the starting shares must be 0 or more, but they are $(holdings)"))
    end

    # replace the starting cash and the starting shares -
    market.startcash = cash
    market.startholdings = holdings

    # return the market -
    return market
end

"""
    binshares(market::MySocialMarketModel) -> Vector{Float64}

Return the share of the social players at each bin when every social player looks at every trader it
follows. A social player is a player whose seat has `market.pricesensitive[i] == false`. For the social
player in seat `i`, the sum `total` is the sum of the values `shown[j]` that the traders showed in the last
step, over the traders `j` in `market.graph.followed[i]`. Under `ReadIntentions()`, `shown` is
`market.lastorders`, and under `ReadColors()`, `shown` is `market.lastcolors`. The bin is
`neighborhoodbin(total, S ⋅ followed, B, market.rounding)`, where `followed` is the number of traders that
seat `i` follows, `B = div(market.number_of_bins - 1, 2)`, and the largest shown value `S` is `1` under
`ReadIntentions()` and `K = div(market.number_of_colors - 1, 2)` under `ReadColors()`. The function ignores
the attention weights, so a player looks at all the traders it follows, and the function draws no random
number. Entry `b + B + 1` of the result is the number of social players with bin `b`, divided by the number
of social players, for the bins `b = -B, ..., B`. When no player is social, all `market.number_of_bins`
entries are `0.0`. The function does not change the market.

### Arguments
- `market::MySocialMarketModel`: the market; the function does not change it.

### Returns
- `Vector{Float64}`: the `market.number_of_bins` shares, in the order of the bins `-B` to `B`, which sum to
  `1.0` when at least one player is social.

### Example
```julia
# market comes from build(MySocialMarketModel, ...) and has run for some steps
shares = binshares(market);
shares[5]   # with nine bins, the share of the social players at bin 0, when every social player looks at every trader it follows
```
"""
function binshares(market::MySocialMarketModel)::Vector{Float64}

    # count the social players at each bin; entry b + B + 1 holds bin b -
    bins = market.number_of_bins # the number of bins
    B = div(bins - 1, 2) # the bins run from -B to B
    K = div(market.number_of_colors - 1, 2) # the colors run from -K to K
    shown = market.lastorders # the shown values under ReadIntentions()
    S = 1 # the largest shown value under ReadIntentions()
    if (market.reading isa ReadColors)
        shown = market.lastcolors # the shown values under ReadColors()
        S = K # the largest shown value under ReadColors()
    end
    counts = zeros(Int64, bins)
    number_of_social = 0
    for i in 1:length(market.pricesensitive)

        # skip a price-sensitive player, which does not read the traders it follows -
        if (market.pricesensitive[i] == true)
            continue
        end

        # add up the shown values of every trader that seat i follows -
        total = 0
        for j in market.graph.followed[i]
            total += shown[j]
        end

        # read the bin of the player from the sum, and count the player at that bin -
        bin = neighborhoodbin(total, S * length(market.graph.followed[i]), B, market.rounding)
        counts[bin + B + 1] += 1
        number_of_social += 1
    end

    # with no social player, return zeros -
    shares = zeros(Float64, bins)
    if (number_of_social == 0)
        return shares
    end

    # divide each count by the number of social players -
    for k in 1:bins
        shares[k] = counts[k] / number_of_social
    end

    # return the shares -
    return shares
end

"""
    traderpolicy(market::MySocialMarketModel, i::Int64) -> MyTraderPolicyModel

Return the policy of the player in seat `i`, built from row `i` of `market.rules`. With the colors running
from `-K` to `K` and `K = div(market.number_of_colors - 1, 2)`, the base rule of the policy for middle color
`s` is the rule number `market.rules[i, s + K]`. The policy has the number of colors, the number of bins, and
the largest step `market.maxstep` of the market. A price-sensitive player has base rules too, which a step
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
policytraits(policy).meansignal   # the mean signal of the policy of the player in seat 7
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

    # build the policy from the base rules, with the colors, the bins, and the largest step of the market -
    return build(MyTraderPolicyModel, (colors = market.number_of_colors, bins = market.number_of_bins, maxstep = market.maxstep, rules = rules))
end
