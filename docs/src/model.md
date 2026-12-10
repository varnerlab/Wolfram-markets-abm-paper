# The model

```@meta
CurrentModule = SocialGraphMarkets
```

The market holds ``N`` traders on a directed social graph and runs in steps ``t = 1, 2, \dots``. In
each step, every trader forms an intention to buy, hold, or sell one share. A social player forms its
intention from the intentions of the traders it follows, while a price-sensitive player forms its
intention from the dealer's price. The intentions that the players can back with cash or a share become
orders, the orders trade with each other, and a dealer fills the orders that are left over and sets the
price. In an open market, players leave under the exit rule of the market, for example when a player owns
no share or its cash is below the dealer's price, and a new player takes the seat of each player who
leaves. The section
[Settings and their names in the code](@ref) lists every setting of the model with its symbol.

## The social graph

The social graph is directed. Trader ``i`` follows the traders in its follow set ``F_i``, so trader
``i`` is a follower of each of them, and ``n_i`` is the number of traders in the follow set ``F_i``. A
trader who appears in many follow sets has many followers. Each link from
trader ``i`` to a trader ``j`` in the follow set ``F_i`` carries an attention weight ``\alpha_{ij}``,
the chance that trader ``i`` looks at trader ``j`` in a step. The builder `build(MySocialGraphModel, ...)`
draws each attention weight ``\alpha_{ij}`` uniformly between the two numbers of the setting
`attention`, which lie between ``0`` and ``1``, and the same settings, including the setting `seed`,
give the same graph. The setting `kind` chooses one of four kinds of graph:

- Grid, `GridSocialGraph()`: the ``N`` traders sit on a square grid that wraps around at its edges, and
  each trader follows its 4 nearest neighbors, up, down, left, and right. The number of traders ``N``
  must be a square number, at least ``9``.
- Random graph, `RandomSocialGraph()`: each trader follows a number of traders drawn from a Poisson
  distribution with mean `mean_followed` and kept between ``1`` and ``N - 1``. Each followed trader is
  drawn uniformly from the other traders, with no trader followed twice.
- Preferential-attachment graph, `PreferentialSocialGraph()`: the traders join one at a time, in a
  random order. Each trader follows a number of the traders who joined before it, drawn from a Poisson
  distribution with mean `mean_followed` and kept between ``1`` and the number of traders who joined
  before it. An earlier trader is picked with a chance proportional to one plus its number of followers
  so far, so a few traders collect many followers and become hubs. The first trader to join follows no
  one.
- Small-world graph, `SmallWorldSocialGraph()`: the traders sit on a ring, and each trader follows its
  `mean_followed` nearest traders on the ring. Each link of trader ``i`` then moves, with the chance
  `rewire`, to a trader drawn uniformly from the traders, other than trader ``i`` itself, that trader
  ``i`` does not yet follow. The moved links give shortcuts across the ring.

## Seats, players, and intentions

The market has one seat for each trader of the social graph. A seat keeps its place in the graph: its
follow set, its followers, and its attention weights. The player in a seat is the trader who trades
from it, and in an open market a new player takes the seat of a player who leaves, so the graph stays
fixed while the players change. A player is either social or price-sensitive. A social player reads the
intentions of the traders its seat follows, and a price-sensitive player reads only the dealer's price.
Every player holds cash and a whole number of shares.

In step ``t``, the player in seat ``i`` forms the intention ``x_i(t)``: Buy (``1``), Hold (``0``), or
Sell (``-1``). The orders of the player in step ``t`` come from the intention ``x_i(t)``, and so do the
Buy share and the Sell share of step ``t`` (see [What a run records](@ref)). The followers of seat ``i``
read the shown intention ``\hat{x}_i(t)`` of seat ``i`` in step ``t + 1``, whether the player in seat
``i`` is social or price-sensitive, and whether or not the player could back the intention ``x_i(t)``
with cash or a share. The shown intention ``\hat{x}_i(t)`` equals the
intention ``x_i(t)`` when the player in seat ``i`` stays, and it is Hold when the player in seat ``i``
leaves at the end of step ``t`` and a new player takes the seat:

```math
\hat{x}_i(t) =
\begin{cases}
x_i(t) & \text{if the player in seat } i \text{ stays after step } t, \\
0 & \text{if the player in seat } i \text{ leaves at the end of step } t.
\end{cases}
```

The followers of a seat therefore never read the last intention of a player who leaves. Under the exit
rule `ExitWhenEmpty()`, for example, a player who sells its last share in step ``t`` leaves at the end of
step ``t``, and its followers read Hold, not its intention ``x_i(t)``, in step ``t + 1``. Under the exit
rule `NoExit()`, no player leaves, and the shown intention ``\hat{x}_i(t)`` always equals the intention
``x_i(t)``. The market starts with the shown intention ``\hat{x}_i(0) = 0`` at every seat, so in step
``1`` every social player reads Hold from every trader it follows.

## The hidden color

Each social player has a hidden color ``s_i(t)``, a whole number from ``-K`` to ``K``. The setting
`colors` gives the number of colors ``C = 2K + 1``, an odd number at least ``3``. The examples on this
site use ``C = 5`` colors, so ``K = 2``. The colors form a ladder from the Sell end ``-K`` to the Buy
end ``K``, and the colors from ``-K + 1`` to ``K - 1`` are the middle colors. The color ``s_i(t)`` is
hidden: the followers of seat ``i`` read only its shown intention ``\hat{x}_i(t)``. The intention
``x_i(t)`` of a social player follows from its color ``s_i(t)``:

```math
x_i(t) =
\begin{cases}
1 & \text{if } s_i(t) = K, \\
-1 & \text{if } s_i(t) = -K, \\
0 & \text{otherwise.}
\end{cases}
```

## The bin and its rounding

In step ``t``, a social player in seat ``i`` looks at each trader ``j`` in its follow set ``F_i`` with
the chance ``\alpha_{ij}``, and adds up the shown intentions ``\hat{x}_j(t - 1)`` of the traders it looks
at. With ``\xi_{ij}(t) = 1`` when the player looks at trader ``j`` and ``\xi_{ij}(t) = 0`` otherwise, the
sum ``z_i(t)`` is:

```math
z_i(t) = \sum_{j \in F_i} \xi_{ij}(t)\, \hat{x}_j(t - 1)
```

A trader that the player does not look at adds nothing to the sum ``z_i(t)``, as a shown intention of
Hold would.
For a player who follows at least one trader, the bin ``b_i(t)`` rescales the sum ``z_i(t)`` to the
range from ``-4`` to ``4`` and rounds it to the nearest whole number:

```math
b_i(t) = \operatorname{round}\left(\frac{4\, z_i(t)}{n_i}\right) \in \{-4, -3, \dots, 4\}
```

The sum ``z_i(t)`` is divided by ``n_i``, the number of traders in the follow set ``F_i``, and not by
the number of traders that the player looked at. For a player who follows 4 traders, the bin ``b_i(t)``
equals the sum ``z_i(t)``. A player who follows no one has the bin ``b_i(t) = 0``, and among the four
kinds of graph, only the first trader to join a preferential-attachment graph follows no one. A value of
``4 z_i(t) / n_i`` exactly halfway between two whole numbers occurs only when ``n_i`` is a multiple of
8, and the setting `rounding` decides which way such a value goes. The default rounding,
`RoundHalfTowardZero()`, sends a half toward bin ``0``, so ``1.5`` becomes bin ``1`` and ``-1.5``
becomes bin ``-1``. The rounding `RoundHalfDown()` sends a half down, toward Sell, so ``1.5`` becomes
bin ``1`` and ``-1.5`` becomes bin ``-2``. Every trader on the grid follows 4 traders, so the two
roundings give the same bins on the grid.

Called after step ``t``, the function `binshares(market)` returns the share of the social players at each
of the nine bins ``b = -4, \dots, 4`` in step ``t + 1`` when every social player looks at every trader it
follows, that is, with every ``\xi_{ij}(t + 1) = 1``. The sum ``z_i(t + 1)`` of each social player then
adds the shown intentions ``\hat{x}_j(t)`` of all ``n_i`` traders in the follow set ``F_i``, the bin
``b_i(t + 1)`` uses the setting `rounding` of the market, and the function draws no random number.
Price-sensitive players are not counted, so the nine shares sum to ``1`` whenever at least one player is
social, and the function returns nine zeros when no player is social.

## The base rule, the rule number, and the policy

A base rule gives a signal ``a_b`` for each of the nine bins ``b = -4, \dots, 4``: Buy (``1``), Hold
(``0``), or Sell (``-1``). There are ``3^9 = 19{,}683`` base rules. The rule number ``R`` of a base rule
reads its nine signals as the digits of a number in base 3, with the signal ``a_{-4}`` at bin ``-4`` as
the lowest digit:

```math
R = \sum_{b=-4}^{4} \left(a_b + 1\right) 3^{\,b + 4}
```

The rule number ``R`` runs from ``0``, the base rule that signals Sell at every bin, to ``19{,}682``,
the base rule that signals Buy at every bin, and the rule number ``9{,}841`` belongs to the base rule
that signals Hold at every bin. The functions `rulesignals(R)` and `rulenumber(signals)` convert
between a rule number ``R`` and its nine signals. Four traits summarize a base rule: its mean signal,
its signal slope, its Hold share, and its resting signal. The mean signal of a base rule is the mean of
its nine signals ``a_b``, and the signal slope of a base rule is the least-squares slope of its nine
signals ``a_b`` against the bin ``b``:

```math
\text{mean signal} = \frac{1}{9} \sum_{b=-4}^{4} a_b,
\qquad
\text{signal slope} = \frac{\sum_{b=-4}^{4} b\, a_b}{\sum_{b=-4}^{4} b^{2}} = \frac{1}{60} \sum_{b=-4}^{4} b\, a_b
```

The Hold share of a base rule is the share of its nine signals that are Hold, and its resting signal
is ``a_0``, the signal at bin ``0``. The function `ruletraits(R)` returns the four traits of the base
rule with rule number ``R``.

A policy gives each middle color its own base rule. The policy ``\pi_i`` of the player in seat ``i``
holds one rule number ``R_{i,s}`` for each of the ``C - 2`` middle colors ``s = -K + 1, \dots, K - 1``,
and its signal ``\pi_i(s, b)`` for middle color ``s`` and bin ``b`` is the signal of the base rule
``R_{i,s}`` at bin ``b``. The four traits of a policy are the means of the traits of its ``C - 2`` base
rules, which the function `policytraits(policy)` returns. Every player has a policy, and a step uses
the policy ``\pi_i`` only when the player in seat ``i`` is social.

## The ladder and the news

At the start of step ``t``, a social player in seat ``i`` has the color ``s_i(t - 1)`` of the step
before. A player at either end of the ladder returns to color ``0``. A player at a middle color moves
by the signal ``\pi_i(s_i(t - 1), b_i(t))`` of its policy for its own color and its bin: one color up
on a Buy signal, no move on a Hold signal, and one color down on a Sell signal. The color ``s_i'(t)``
before news is:

```math
s_i'(t) =
\begin{cases}
0 & \text{if } s_i(t - 1) = -K \text{ or } s_i(t - 1) = K, \\
s_i(t - 1) + \pi_i\left(s_i(t - 1),\, b_i(t)\right) & \text{otherwise.}
\end{cases}
```

News then moves the color ``s_i'(t)`` at random. With the news chance ``\nu`` (the setting `news`), the
color ``s_i'(t)`` moves one color up with the chance ``\nu / 2`` and one color down with the chance
``\nu / 2``, and is then kept between ``-K`` and ``K``. News applies also to a player who has just
returned to color ``0`` from an end. The color after news is the new color ``s_i(t)``, which sets the
intention ``x_i(t)`` of the step.

## The entry mix

Each new player draws its policy from the entry mix when it takes its seat. The entry mix draws the
nine signals of each base rule one at a time, each independently of the others. For middle color
``s``, the chance of the signal ``a`` at bin ``b`` is proportional to
``\exp\left(h_{s}\,a + J_{s}\,(b/4)\,a - \mu_{s}\,|a|\right)``, so that the chance is:

```math
p_s(a \mid b) =
\frac{\exp\left(h_{s}\,a + J_{s}\,(b/4)\,a - \mu_{s}\,|a|\right)}
{\sum_{a' \in \{-1, 0, 1\}} \exp\left(h_{s}\,a' + J_{s}\,(b/4)\,a' - \mu_{s}\,|a'|\right)}
```

The three settings of middle color ``s`` are the lean ``h_s`` (the setting `lean`), the conformity
``J_s`` (the setting `conformity`), and the Hold preference ``\mu_s`` (the setting `hold`). A positive
lean ``h_s`` favors Buy signals, and a negative lean ``h_s`` favors Sell signals. A positive conformity
``J_s`` favors the signal that has the sign of the bin ``b``, so that the player moves with the traders
it follows, and a negative conformity ``J_s`` favors the signal of the opposite sign. A positive Hold
preference ``\mu_s`` favors Hold signals. Each setting is either one finite real number, which every
middle color uses, or a `Dict` with one finite real number for each middle color ``s``. With
``h_s = J_s = \mu_s = 0``, each signal has the chance ``1/3`` at every bin, so every one of the 19,683
base rules is equally likely; this case is uniform entry. For any conformity ``J_s`` and Hold
preference ``\mu_s``, a positive lean ``h_s`` gives the base rules drawn for middle color ``s`` a
positive expected mean signal, and a negative lean ``h_s`` gives them a negative expected mean signal.

The entry mix also holds the chance ``q`` (the setting `pricesensitive`) that a new player is
price-sensitive. A price-sensitive player draws a policy too, which a step does not use, so that every
entry takes the same number of random numbers (see [Random streams](@ref)). The players who start the
market draw from the entry mix in the same way, at step ``0``. The function `setentrymix!(market, mix)`
replaces the entry mix between two runs: the players already in the seats keep their policies, and
every player who enters later draws from the new entry mix.

## Price-sensitive players

A price-sensitive player does not read the traders its seat follows. The player keeps a moving average
``m_i`` of the dealer's price and a spread ``\sigma_i``, the average distance of the price from the
moving average ``m_i``. Every player draws an averaging window ``w_i`` uniformly from the range of the
setting `windows` and a band width ``\beta_i`` uniformly from the range of the setting `bands` when it
enters, and a step uses them only when the player is price-sensitive. The moving average ``m_i`` of a
new player starts at the dealer's price at entry, and its spread ``\sigma_i`` starts at 1% of the
dealer's price at entry. In each step ``t``, a price-sensitive player reads the dealer's price ``P`` at the
start of the step, the price after the fills of step ``t - 1``. The player updates its moving average
``m_i`` first, and then its spread ``\sigma_i`` with the new moving average ``m_i``:

```math
m_i \leftarrow m_i + \frac{P - m_i}{w_i},
\qquad
\sigma_i \leftarrow \sigma_i + \frac{\lvert P - m_i \rvert - \sigma_i}{w_i}
```

The player then acts with the activity chance ``\gamma`` (the setting `activity`). A player who acts
intends to buy when the price ``P`` is below its band, ``P < m_i - \beta_i \sigma_i``, and intends to
sell when the price ``P`` is above its band, ``P > m_i + \beta_i \sigma_i``. A player who does not act,
or who sees the price ``P`` inside its band, intends to hold. The moving average ``m_i`` and the spread
``\sigma_i`` change in every step, whether or not the player acts.

## Orders and the queues

An order asks to buy or to sell one share. In step ``t``, the market visits the seats in a random order,
and the intention of each player becomes an order when the player can back it. A Buy intention becomes
a Buy order at the back of the buy queue when the player's cash is at least the dealer's price ``P``,
and a Sell intention becomes a Sell order at the back of the sell queue when the player owns at least
one share. An intention that the player cannot back is rejected and places no order, and a Hold
intention places no order.

The two queues are first in, first out. An order placed at step ``t_0`` is canceled at step ``t`` when
``t - t_0 \ge \tau``, where ``\tau`` is the patience (the setting `patience`). The cancellation runs
after the new orders of the step join the queues and before any order trades, so an order can trade in
the ``\tau`` steps from ``t_0`` to ``t_0 + \tau - 1``.

After the cancellation, the Buy order at the front of the buy queue and the Sell order at the front of
the sell queue trade with each other, one pair at a time, until one queue is empty. Each trade moves one
share from the seller to the buyer, and the buyer pays the seller the dealer's price ``P``, which the
trades between players do not change. Before each trade, the market checks the two orders again. When
both orders belong to the same player, the older order is canceled. A Buy order whose player no longer
has the cash ``P`` is removed and counted as rejected, and so is a Sell order whose player no longer
owns a share.

## The dealer

The dealer holds the cash ``W`` and the shares ``Q``, and it keeps the product ``WQ`` fixed. The
dealer's price is:

```math
P = \frac{W}{Q}
```

The dealer starts with ``Q_0 = d N`` shares, where ``d`` is the depth (the setting `depth`), and with
the cash ``W_0 = P_0 Q_0`` that makes its price equal to the starting price ``P_0`` (the setting
`price`). After the trades between players, the dealer fills the orders that are left, one share at a
time, up to ``L`` filled orders in a step, counted over Buy orders and Sell orders together. The fill
limit is ``L = \max\left(1, \operatorname{round}(\ell N)\right)``, where ``\ell`` is the fill limit per
trader (the setting `limit_per_trader`), so the fill limit ``L`` grows with the number of traders
``N``. The dealer takes the order at the front of the buy queue while the buy queue holds orders, and
then the order at the front of the sell queue. Each fill keeps the product ``WQ`` fixed:

- For a Buy order, the dealer sells one share for ``W / (Q - 1)`` and then holds ``Q - 1`` shares. The
  dealer never sells its last share: when the dealer holds fewer than 2 shares, it stops filling orders
  for the step.
- For a Sell order, the dealer buys one share for ``W / (Q + 1)`` and then holds ``Q + 1`` shares.

A Buy order whose player cannot pay the fill price ``W / (Q - 1)`` is removed and counted as rejected,
and so is a Sell order whose player no longer owns a share. A rejected order does not count toward the
fill limit ``L``. The orders that the dealer does not fill wait in their queue for the next step. The
product ``WQ`` stays fixed, so the price ``P`` depends only on the dealer's shares ``Q``. With ``P`` and
``Q`` the price and the shares before the fills of a step, a net sale of ``k`` shares by the dealer, a
negative ``k`` when the dealer buys more shares than it sells, moves the price to:

```math
P' = P \left(\frac{Q}{Q - k}\right)^{2}
```

## Leaving and entering

The exit rule (the setting `exitrule`) says when a player leaves. The check runs at the end of each step
``t``, after the dealer's fills, and the exit rule makes the market closed or open:

- Under the exit rule `NoExit()`, the market is closed: no player leaves and no player enters, so the
  total cash and the total shares of the players and the dealer stay fixed.
- Under the exit rule `ExitWhenEmpty()`, the market is open, and a player leaves when it owns no share,
  or when its cash is below the dealer's price ``P`` after the fills of step ``t``. Only a player who
  entered before step ``t`` can leave at step ``t``, so every new player takes part in at least one full
  step. The rule applies to social and price-sensitive players alike.
- Under the exit rule `RandomTurnover(chance)`, the market is open, and the player in each seat leaves
  with the chance `chance` in each step, whatever its cash and its shares.

A player who leaves takes its cash and its shares out of the market, and its orders in the two queues
are canceled. A new player takes the seat at the end of the same step ``t`` and keeps the follow set,
the followers, and the attention weights of the seat. The new player is price-sensitive with the chance
``q`` and social otherwise, and it draws its policy from the entry mix and its averaging window
``w_i`` and band width ``\beta_i`` from their ranges. The new player starts with the starting cash (the
setting `cash`), the starting shares (the setting `holdings`), and the color ``0``. The shown intention
of the seat is Hold, ``\hat{x}_i(t) = 0``, so in step ``t + 1`` the followers of the seat read Hold, not
the last intention ``x_i(t)`` of the player who left.
The function `setstartingbudget!(market, cash, holdings)` changes the starting cash and the starting shares
between two runs: the players already in the seats keep their cash and their shares, and every player who
enters later starts with the new values.

Under the exit rule `ExitWhenEmpty()`, the starting cash also sets an upper limit on how far an entry
mix that leans toward Buy can raise the dealer's price ``P``. A new player who takes a seat at the end
of step ``t`` with starting cash below the price ``P`` cannot back a Buy intention. The new player takes
part in step ``t + 1``, its first full step, and leaves at the end of step ``t + 1`` when its cash is
still below the price ``P`` after the fills, so it stays only if it sells a share in step ``t + 1`` or
the price ``P`` falls to its cash or below. The cash of a player grows only when the player sells a
share, so while the price ``P`` is above the starting cash, only the players who have sold shares can
buy. Two sets of runs of 256 × 256 traders, with the conformity ``J_s = 0`` and the Hold preference
``\mu_s = 0`` at every middle color ``s`` and the news chance ``\nu = 0.01``, show the price leveling
off below that limit. With the starting cash `1000.0`, the starting shares `10`, and the chance
``q = 20/225``, the lean ``h_s = 0.5`` held for 10,000 steps raised the price above 332 in four runs,
to a peak between 338 and 341 about 5,000 to 6,500 steps into the lean, and the price then stayed near
332, one third of the starting cash. With ``q = 0`` and new players who bring the starting cash
`2000.0` and the starting shares `10`, the lean ``h_s = 0.5`` held for 2,000 steps raised the price to
between 950 and 1,039, about half of that starting cash, and in three of four runs the price stayed in
that range for the last 280 to 430 steps of the lean. The price did not level off with every starting
cash and starting shares: with the starting cash `300.0`, the starting shares `3`, and ``q = 20/225``, the price in four
runs was still rising when the lean ``h_s = 0.5`` of 10,000 steps ended, with a median over the last
1,000 steps of 243.5 to 264.3, 81% to 88% of the starting cash.

## The order of a step

A step ``t`` runs eight parts, in this order:

1. Each social player forms its new color ``s_i(t)`` and its intention ``x_i(t)`` from the shown
   intentions ``\hat{x}_j(t - 1)`` of the step before.
2. Each price-sensitive player forms its intention ``x_i(t)`` from the dealer's price ``P`` at the start
   of the step.
3. The intentions that the players can back become orders at the backs of the two queues, with the
   seats visited in a random order.
4. The orders that have waited ``\tau`` steps are canceled.
5. The orders at the fronts of the two queues trade with each other at the dealer's price ``P``.
6. The dealer fills up to ``L`` of the orders that are left, and its price ``P`` moves.
7. The intentions ``x_i(t)`` of the step become the shown intentions ``\hat{x}_i(t)`` that the followers
   read in step ``t + 1``, in place of the shown intentions ``\hat{x}_i(t - 1)``.
8. The exit rule marks the players who leave, a new player takes each of their seats, and the shown
   intention ``\hat{x}_i(t)`` of each seat of a player who leaves becomes Hold. The orders of the
   players who left are removed from the two queues.

Every social player reads the shown intentions ``\hat{x}_j(t - 1)`` of the step before, and every
price-sensitive player reads the same price ``P``, so in parts 1 and 2 no player reads a color or an
intention formed earlier in the same step. The function `step!(market, t)` runs one step, and the function
`simulate(market, number_of_steps)` runs many steps and records them.

## What a run records

The function `simulate(market, number_of_steps)` returns four records of the run:

- The record, a table with one row per step: the step, the dealer's price ``P`` after the fills, the
  Buy share and the Sell share, the numbers of new Buy orders, of new Sell orders, of trades between
  players, of orders that the dealer filled, of canceled orders, and of rejected intentions and orders,
  the dealer's net sale, the lengths of the two queues, the number of players who left, the share of
  players who can buy and the share of players who can sell, the number of price-sensitive players, the
  number of social players in the seats of the panic group (see [A forced panic](@ref)), and the trait
  means, the means over the social players of the mean signal, the signal slope, and the Hold share of
  their policies.
- The color counts, a matrix with one row per step and one column per color: the number of social
  players at each color.
- The snapshots, taken at the end of the steps that the keyword `snapshots` of `simulate(...)` chooses,
  after new players are seated: the color, the cash, the shares, the age, the policy, and whether the
  player is price-sensitive, for the player in every seat. The age of a player is the number of steps
  since it entered. At the seat of a player who leaves, the snapshot holds the new player, while the
  color counts of the same step count the player who left.
- The leavers, a table with one row for each player who leaves: the step, the seat, the age, whether the
  player was price-sensitive, the four traits of its policy, and the cash and the shares that it takes
  out of the market. Setting the keyword `leavers` of `simulate(...)` to `false` turns the leavers table
  off for a run in which many players leave in each step, and the record still counts the players who
  leave.

The Buy share is the share of the social players at the Buy end ``K``, the social players who intend to
buy, and the Sell share is the share of the social players at the Sell end ``-K``. A player who can buy
has the cash for one share at the dealer's price ``P``, and a player who can sell owns at least one
share. The share of players who can buy and the share of players who can sell are taken over all
players, social and price-sensitive. The columns of one row describe the market at two moments. The Buy
share, the Sell share, the counts of social players at each color, and the number of social players in
the seats of the panic group describe the players who held the seats during the step, counted before
any player leaves, so a player who sells its last share and leaves at the end of the step still counts
in that step. The shares of players who can buy and who can sell, the number of price-sensitive
players, and the trait means describe the market at the end of the step, after new players are seated.

In a panic step ``t``, every social player in the seats of the panic group is at the Sell end ``-K``.
Let ``n(t)`` be the number of social players during step ``t``, the sum of the color counts of the step,
``n_{-K}(t)`` the color count at the Sell end ``-K``, and ``g(t)`` the number of social players in the
seats of the panic group (the column `panicsocial` of the record). The Sell share of the other social
players, the social players outside the panic group, is then:

```math
\frac{n_{-K}(t) - g(t)}{n(t) - g(t)}
```

A run stores no value per seat in each step, and the state of every seat is kept only in the snapshots.
The function `saverun(folder, run)` writes the record, the leavers, the color counts, and the snapshots
of a run into a folder, and the function `savegraph(path, graph)` writes the follow sets and the
attention weights of a social graph into one file.

## Random streams

The market draws its random numbers from six separate streams, each a seeded random number generator
held in a field of the market. The attention stream `attentionrng` decides whether a social player looks
at each trader it follows, the news stream `newsrng` gives the news, the activity stream `pricerng`
decides whether a price-sensitive player acts, and the order stream `orderrng` shuffles the seats before
their intentions become orders. The entry stream `entryrng` gives each new player the draws that decide
whether it is price-sensitive, its policy, its averaging window, and its band width. Under the exit rule
`RandomTurnover(chance)`, the turnover stream `turnoverrng` gives the draw that decides whether the
player in each seat leaves. The setting `seed` of the market seeds a master generator, which seeds the
attention, news, activity, order, and turnover streams and gives the entry seed `entryseed`. Before each
entry, the market reseeds the entry stream from three numbers: the entry seed, the seat, and the step of
the entry. The social graph is built from its own setting `seed`.

The draws follow a fixed pattern. In every step, each seat takes its attention draws, its news draw, and
its activity draw, whatever player the seat holds, and the shuffle takes ``N - 1`` draws. Under the exit
rule `RandomTurnover(chance)`, each seat also takes one turnover draw in every step. Two runs on the same
social graph with the same seed therefore draw the same random numbers from the attention, news,
activity, and order streams in every step, whatever other settings the two runs differ in, and from the
turnover stream when both runs use the exit rule `RandomTurnover(chance)`. Each entry takes the same
number of draws from the entry stream, whether the new player is social or price-sensitive, and the
draws of a new player depend only on the entry seed, its seat, and its step. A seat that changes players
at the same step in two runs with the same seed, the same number of colors ``C``, and the same entry mix
therefore gets two new players that agree in whether they are price-sensitive and in their policies,
whatever happened at the other seats. With the same settings `windows` and `bands`, the two new players
also have the same averaging window and the same band width.

The same settings and the same seeds give the same run on the version of Julia recorded in the file
`Manifest.toml` of the repository, Julia 1.12.7. Another version of Julia can draw different random
numbers from the same seeds, and then builds a different social graph and runs a different market. A
later study that needs the same social graph reads it back with `loadgraph(path)` from the file that
`savegraph(path, graph)` wrote.

## A forced panic

The function `simulate(...)` can force a panic. The keyword `panicgroup` of `simulate(...)` takes a list
of seats, the panic group, and the keyword `panicsteps` takes a list of steps, the panic steps. In each
panic step, a social player in a seat of the panic group moves to the Sell end ``-K`` after the ladder
and the news, and a price-sensitive player in a seat of the panic group intends to sell, so the player in
every seat of the panic group intends to sell. A player who owns no share cannot back its Sell
intention, and the intention is rejected. The
function `mostfollowed(graph, number; skip, seed)` ranks the traders by their number of followers, from
most to fewest, and returns the traders ranked `skip + 1` to `skip + number`, so a panic group can hold
the most-followed traders or the traders at any other place in the ranking. The function
`followercounts(graph)` returns the number of followers of each trader.

On the grid, every trader has 4 followers, and on the small-world graph with a small chance `rewire`,
most traders share a few numbers of followers, so many traders tie in the ranking. Ties broken by trader
number would make a panic group drawn from a tie a block of neighboring seats, and many of the followers
of the block would be members of the block. The function `mostfollowed(...)` therefore always breaks the
ties at random, with a random number generator seeded by the keyword `seed`, `1` by default, and spreads
a panic group drawn from a tie over the graph. The seed changes only the order within a tie, so the
number of followers of each rank is the same for every seed. The function
`groupfollowers(graph, group)` returns two numbers for a panic group: the total `total`, the number of
links from any trader to a member of the group, and the outside count `outside`, the number of those
links that come from traders outside the group. A seat listed twice in the group counts once. Two panic
groups with the same total `total` can differ in the outside count `outside`, and only the links from
outside the group carry the panic to the other traders, so a study reports both numbers for its panic
group.

## Settings and their names in the code

Each setting is a field of the `NamedTuple` that a `build(...)` method takes, and the column "Built by"
names the type that the method builds.

| Symbol | Setting | Built by | Meaning |
|:-------|:--------|:---------|:--------|
| ``N`` | `number_of_traders` | `MySocialGraphModel`, `MyDealerModel` | the number of traders, one seat for each trader |
| | `kind` | `MySocialGraphModel` | the kind of graph |
| | `mean_followed` | `MySocialGraphModel` | on the random and preferential-attachment graphs, the mean of the Poisson draw of the number of traders that a trader follows, before the number is kept between ``1`` and the number of traders it can follow, a mean from ``1`` to the smaller of ``N - 1`` and ``700``; on the small-world graph, the number of traders that each trader follows, a whole number from ``1`` to ``N - 1`` |
| ``\alpha_{ij}`` | `attention` | `MySocialGraphModel` | the lowest and the highest attention weight |
| | `rewire` | `MySocialGraphModel` | the chance that a link of the small-world graph moves |
| | `seed` | `MySocialGraphModel`, `MySocialMarketModel` | the seed of the graph, and the seed of the master generator of the market, from which the six random streams of the market take their seeds |
| ``C`` | `colors` | `MyEntryMixModel`, `MySocialMarketModel` | the number of hidden colors, ``C = 2K + 1`` |
| ``h_s`` | `lean` | `MyEntryMixModel` | the lean of middle color ``s`` |
| ``J_s`` | `conformity` | `MyEntryMixModel` | the conformity of middle color ``s`` |
| ``\mu_s`` | `hold` | `MyEntryMixModel` | the Hold preference of middle color ``s`` |
| ``q`` | `pricesensitive` | `MyEntryMixModel` | the chance that a new player is price-sensitive |
| ``P_0`` | `price` | `MyDealerModel` | the starting price of the dealer |
| ``d`` | `depth` | `MyDealerModel` | the starting shares of the dealer per trader |
| ``\ell`` | `limit_per_trader` | `MyDealerModel` | the fill limit per trader, so that ``L = \max(1, \operatorname{round}(\ell N))`` |
| ``\nu`` | `news` | `MySocialMarketModel` | the news chance |
| ``\tau`` | `patience` | `MySocialMarketModel` | the number of steps after which an order is canceled |
| ``\gamma`` | `activity` | `MySocialMarketModel` | the chance that a price-sensitive player acts in a step |
| ``w_i`` | `windows` | `MySocialMarketModel` | the shortest and the longest averaging window, in steps |
| ``\beta_i`` | `bands` | `MySocialMarketModel` | the narrowest and the widest band width |
| | `cash` | `MySocialMarketModel` | the starting cash of each new player |
| | `holdings` | `MySocialMarketModel` | the starting shares of each new player |
| | `exitrule` | `MySocialMarketModel` | the exit rule: `NoExit()`, `ExitWhenEmpty()`, or `RandomTurnover(chance)` |
| | `rounding` | `MySocialMarketModel` | the bin rounding: `RoundHalfTowardZero()` or `RoundHalfDown()` |
