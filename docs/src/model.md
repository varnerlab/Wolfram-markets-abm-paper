# The model

```@meta
CurrentModule = SocialGraphMarkets
```

The market holds ``N`` traders on a directed social graph and runs in steps ``t = 1, 2, \dots``. In
each step, every trader forms an intention to buy, hold, or sell one share. A social player forms its
intention from what the traders it follows showed in the step before, while a price-sensitive player
forms its intention from the dealer's price. The intentions that the players can back with cash or a
share become orders. The orders that can trade under the fill rule of the market are matched with each
other, and a dealer fills the orders that are left over and can trade, and sets the price. In an open
market, players leave under the exit rule of the market, for example when a player owns no share or its
cash is below the dealer's price, and a new player takes the seat of each player who leaves. The section
[Settings and their names in the code](@ref) lists every setting of the model with its symbol.

Four settings choose what a social player reads, how finely the player sorts what it reads, how far the
player can move in answer to what it reads, and when an order can trade. The setting `reading` chooses
whether a social player reads the intentions or the colors of the traders it follows (see
[The shown value](@ref)), the setting `bins` gives the number of bins into which a social player sorts
what it reads (see [The sum and the bin](@ref)), the setting `maxstep` gives the largest step ``D``, the
largest number of colors that a social player moves in one step in answer to what it reads (see
[The base rule, the rule number, and the policy](@ref)), and the setting `fill` chooses the fill rule (see
[The fill rule and orders that wait](@ref)). The market of the CHEME 5800 L16a lecture reads intentions,
uses nine bins and the largest step ``D = 1``, and uses the fill rule `FillAtAnyPrice()`, under which
every order can trade at any price, and the [Quick start](quickstart.md) uses the same four settings.

## The social graph

The social graph is directed. Trader ``i`` follows the traders in its follow set ``F_i``, so trader
``i`` is a follower of each of them, and ``m_i`` is the number of traders in the follow set ``F_i``, the
number of traders that trader ``i`` follows. A trader who appears in many follow sets has many
followers. Each link from trader ``i`` to a trader ``j`` in the follow set ``F_i`` carries an attention
weight ``\alpha_{ij}``, the chance that trader ``i`` looks at trader ``j`` in a step. The builder
`build(MySocialGraphModel, ...)` draws each attention weight ``\alpha_{ij}`` uniformly between the two
numbers of the setting `attention`, which lie between ``0`` and ``1``, and the same settings, including
the setting `seed`, give the same graph. The setting `kind` chooses one of four kinds of graph:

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

The kind of graph therefore sets the number of followed traders ``m_i``. Every trader of the grid follows
4 traders and every trader of the small-world graph follows `mean_followed` traders, while ``m_i``
differs from trader to trader on the random graph and on the preferential-attachment graph. No rule of the
model assumes a number of followed traders: the bin of the section [The sum and the bin](@ref) divides
the sum that a trader reads by the largest possible sum of that trader, which grows with its number of
followed traders ``m_i``.

## Seats, players, and intentions

The market has one seat for each trader of the social graph. A seat keeps its place in the graph: its
follow set, its followers, and its attention weights. The player in a seat is the trader who trades
from it, and in an open market a new player takes the seat of a player who leaves, so the graph stays
fixed while the players change. A player is either social or price-sensitive. A social player reads the
traders its seat follows, and a price-sensitive player reads only the dealer's price. Every player holds
cash and a whole number of shares. In step ``t``, the player in seat ``i`` forms the intention
``x_i(t)``: Buy (``1``), Hold (``0``), or Sell (``-1``). The orders of the player in step ``t`` come
from the intention ``x_i(t)``, and so do the Buy share and the Sell share of step ``t`` (see
[What a run records](@ref)).

## The color

Each social player has a color ``s_i(t)``, a whole number from ``-K`` to ``K``. The setting `colors`
gives the number of colors ``C = 2K + 1``, an odd number at least ``3``. The examples on this site use
``C = 5`` colors, so ``K = 2``. The colors form a ladder from the Sell end ``-K`` to the Buy end ``K``,
and the colors from ``-K + 1`` to ``K - 1`` are the middle colors. The intention ``x_i(t)`` of a social
player follows from its color ``s_i(t)``:

```math
x_i(t) =
\begin{cases}
1 & \text{if } s_i(t) = K, \\
-1 & \text{if } s_i(t) = -K, \\
0 & \text{otherwise.}
\end{cases}
```

## The shown value

The followers of seat ``i`` read the shown value ``y_i(t)`` of seat ``i`` in step ``t + 1``, whether the
player in seat ``i`` is social or price-sensitive, and the setting `reading` chooses the shown value. The
largest shown value ``S`` is the largest value that one followed trader can show:

- Intentions read, `ReadIntentions()`: the shown value of every player is its intention,
  ``y_i(t) = x_i(t)``, so the largest shown value is ``S = 1``.
- Colors read, `ReadColors()`: the shown value of a social player is its color, ``y_i(t) = s_i(t)``. A
  price-sensitive player has no color, and its shown value is the color of the end of the ladder that
  matches its intention, ``y_i(t) = K\, x_i(t)``. The largest shown value is ``S = K``.

Under both readings, the shown value ``y_i(t)`` is ``0`` when the player in seat ``i`` leaves at the end
of step ``t`` and a new player takes the seat:

```math
y_i(t) =
\begin{cases}
x_i(t) & \text{with intentions read, if the player in seat } i \text{ stays after step } t, \\
s_i(t) & \text{with colors read, if the social player in seat } i \text{ stays after step } t, \\
K\, x_i(t) & \text{with colors read, if the price-sensitive player in seat } i \text{ stays after step } t, \\
0 & \text{if the player in seat } i \text{ leaves at the end of step } t.
\end{cases}
```

The followers of seat ``i`` read the shown value ``y_i(t)`` whether or not the player in seat ``i``
could back its intention ``x_i(t)`` with cash or a share, and they never read the last intention or the
last color of a player who leaves. Under the exit rule `ExitWhenEmpty()`, for example, a player who sells
its last share in step ``t`` leaves at the end of step ``t``, and its followers read ``0`` in step
``t + 1``. Under the exit rule `NoExit()`, no player leaves, so the shown value ``y_i(t)`` never takes
its last case. The market starts with the shown value ``y_i(0) = 0`` at every seat, so in step ``1``
every social player reads ``0`` from every trader it follows. The market keeps both the intention and the
shown color of every seat, in its fields `lastorders` and `lastcolors`, and a step reads one of the two,
as the setting `reading` says.

With ``C = 3`` colors, so ``K = 1``, every color of a social player is an end of the ladder or color
``0``, the color of a social player equals its intention, and the two readings give the same shown
values. With ``K \ge 2``, a social player at a middle color other than ``0`` intends to hold, so with
intentions read its followers see Hold, while with colors read they see how far up or down the ladder
that player is. The market of the CHEME 5800 L16a lecture reads intentions.

## The sum and the bin

In step ``t``, a social player in seat ``i`` looks at each trader ``j`` in its follow set ``F_i`` with
the chance ``\alpha_{ij}``, and adds up the shown values ``y_j(t - 1)`` of the traders it looks at. With
``\xi_{ij}(t) = 1`` when the player looks at trader ``j`` and ``\xi_{ij}(t) = 0`` otherwise, the sum
``z_i(t)`` is:

```math
z_i(t) = \sum_{j \in F_i} \xi_{ij}(t)\, y_j(t - 1)
```

A trader that the player does not look at adds nothing to the sum ``z_i(t)``, as a shown value of ``0``
would, and still counts in the number of followed traders ``m_i``. Each shown value lies between ``-S``
and ``S``, so the sum ``z_i(t)`` is a whole number from ``-S m_i`` to ``S m_i``, with ``2 S m_i + 1``
possible values, and the largest possible sum ``S m_i`` grows with the number of followed traders
``m_i``. The scaled average ``z_i(t) / (S m_i)`` lies between ``-1`` and ``1`` for every player who
follows at least one trader, whatever its number of followed traders ``m_i`` and whatever the largest
shown value ``S``.

The bins are the whole numbers from ``-B`` to ``B``, and the setting `bins` gives the number of bins
``2B + 1``, an odd number at least ``3``, and at most ``39`` with the largest step ``D = 1`` and fewer
with a larger ``D`` (see [The base rule, the rule number, and the policy](@ref)). For a player who
follows at least one trader, the bin ``b_i(t)`` is the scaled average ``z_i(t) / (S m_i)`` on a scale
from ``-B`` to ``B``, rounded to the nearest whole number:

```math
b_i(t) = \operatorname{round}\left(\frac{B\, z_i(t)}{S\, m_i}\right) \in \{-B, -B + 1, \dots, B\}
```

The sum ``z_i(t)`` is divided by the largest possible sum ``S m_i``, and not by the number of traders
that the player looked at. Bin ``b`` therefore holds the scaled averages from ``(b - 1/2)/B`` to
``(b + 1/2)/B``, and the two end bins ``-B`` and ``B`` are half as wide as the other bins. A player who
follows no one has the bin ``b_i(t) = 0``, and among the four kinds of graph, only the first trader to
join a preferential-attachment graph follows no one. With colors read and ``B = K``, the bin is the
average color ``z_i(t) / m_i`` of the followed traders, rounded to a whole color. The market of the
CHEME 5800 L16a lecture uses nine bins, ``B = 4``, with intentions read, ``S = 1``, so its bin is
``\operatorname{round}(4\, z_i(t) / m_i)``. The function `neighborhoodbin(total, largest, B, rounding)`
returns the bin ``b_i(t)`` from the sum ``z_i(t)``, passed as `total`, and the largest possible sum
``S m_i``, passed as `largest`, in whole-number arithmetic.

## Sums that share a bin

The bin maps the ``2 S m_i + 1`` possible sums of a player to the ``2B + 1`` bins, and the possible
values of ``B z_i(t) / (S m_i)`` lie ``B / (S m_i)`` apart. The largest possible sum ``S m_i`` and the
largest bin ``B`` give three cases:

- More sums than bins, ``S m_i > B``: the bin is a many-to-one map from the sums to the bins. Several sums
  share a bin, about ``S m_i / B`` sums for each bin other than the two end bins and about half as many
  for each end bin, and players whose sums differ but fall in one bin use the same signal of their base
  rules. For a player who follows ``m_i = 30`` traders, with colors read, ``K = 2``, and ``B = 2``, the
  121 possible sums from ``-60`` to ``60`` fall into 5 bins, about 30 sums for each of the bins ``-1``,
  ``0``, and ``1``, so the sum ``20`` and the sum ``40`` both give bin ``1``.
- One sum for each bin, ``S m_i = B``: the bin equals the sum, ``b_i(t) = z_i(t)``, and no two sums share
  a bin. The grid with intentions read and nine bins is this case, because every trader of the grid
  follows ``m_i = 4`` traders and ``B = 4``. A player who follows one trader, with colors read and
  ``B = K``, is this case too.
- Fewer sums than bins, ``S m_i < B``: no two sums share a bin, and the player can never reach some bins.
  With intentions read and nine bins, a player who follows two traders reaches only the bins ``-4``,
  ``-2``, ``0``, ``2``, and ``4``, and a player who follows one trader reaches only the bins ``-4``,
  ``0``, and ``4``.

Every player who follows at least one trader can reach every bin when ``S \ge B``. With intentions read,
``S = 1``, so only three bins, ``B = 1``, satisfy this condition. With intentions read and nine bins, a
player who follows fewer than 4 traders cannot reach every bin, and a player who follows more than 4
traders has sums that share a bin. With colors read, ``K = 2``, and ``B = 2``, the largest shown value
equals the largest bin, ``S = B``, so a player who follows ``m_i`` traders has ``4 m_i + 1`` possible
sums in 5 bins and can reach every bin.

## Ties and the bin rounding

The value ``B z_i(t) / (S m_i)`` is exactly halfway between two whole numbers when
``2 B z_i(t) / (S m_i)`` is an odd whole number, and the setting `rounding` decides which way such a value
goes. The bin rounding has three values:

- Half toward zero, `RoundHalfTowardZero()`: a half goes toward bin ``0``, so ``1.5`` becomes bin ``1``,
  and ``-1.5`` becomes bin ``-1``.
- Half down, `RoundHalfDown()`: a half goes down, toward Sell, so ``1.5`` becomes bin ``1``, and ``-1.5``
  becomes bin ``-2``.
- Half away from zero, `RoundHalfAwayFromZero()`: a half goes away from bin ``0``, so ``1.5`` becomes bin
  ``2``, and ``-1.5`` becomes bin ``-2``.

The bin roundings toward zero and away from zero treat Buy and Sell alike. Whether a half can occur
depends on the largest possible sum ``S m_i`` and on the largest bin ``B``. With intentions read and nine
bins, a half can occur only for a player who follows a multiple of 8 traders, so the three bin roundings
give the same bins on the grid, where every trader follows 4 traders. With colors read, ``K = 2``, and
``B = 2``, a half can occur for every player who follows an even number of traders and for no other
player, so the bin rounding matters on the grid. On the grid, with colors read, ``K = 2``, and ``B = 2``,
a player who looks at its 4 followed traders, one at the Buy end and three at color ``0``, has the sum
``z_i(t) = 2`` and the value ``B z_i(t) / (S m_i) = (2 \cdot 2) / (2 \cdot 4) = 0.5``: its bin is ``0``
under `RoundHalfTowardZero()` and `RoundHalfDown()`, and ``1`` under `RoundHalfAwayFromZero()`.

Called after step ``t``, the function `binshares(market)` returns the share of the social players at
each of the ``2B + 1`` bins ``b = -B, \dots, B`` in step ``t + 1`` when every social player looks at
every trader it follows, that is, with every ``\xi_{ij}(t + 1) = 1``. The sum ``z_i(t + 1)`` of each
social player then adds the shown values ``y_j(t)`` of all ``m_i`` traders in the follow set ``F_i``,
under the setting `reading` of the market, the bin ``b_i(t + 1)`` uses the setting `rounding` of the
market, and the function draws no random number. Price-sensitive players are not counted, so the
``2B + 1`` shares sum to ``1`` whenever at least one player is social, and the function returns
``2B + 1`` zeros when no player is social.

## The base rule, the rule number, and the policy

A base rule gives a signal ``a_b`` for each of the ``2B + 1`` bins ``b = -B, \dots, B``. The setting
`maxstep` gives the largest step ``D``, and each signal ``a_b`` is a whole number of colors from ``-D``
to ``D``: a positive signal is a Buy signal, a negative signal is a Sell signal, and the signal ``0`` is
the Hold signal. A signal moves a player at a middle color by the size ``|a_b|`` of the signal, in
colors, up for a Buy signal and down for a Sell signal, except that a move that would pass an end of the
ladder stops at that end (see [The ladder and the news](@ref)). With ``D = 1``, every signal is Sell
(``-1``), Hold (``0``), or Buy (``1``), and a base rule moves a player one color at most in a step. The
largest step ``D`` is a whole number from ``1`` to ``2K - 1``, the distance from the lowest middle color
``-K + 1`` to the Buy end ``K``. A signal of a size above ``2K - 1`` passes an end of the ladder from
every middle color, so the builders of the policy, the entry mix, and the market reject a largest step
above ``2K - 1``, and with ``C = 3`` colors, ``K = 1``, the only largest step is ``D = 1``.

There are ``(2D + 1)^{2B+1}`` base rules. The rule number ``R`` of a base rule reads its ``2B + 1``
signals as the digits of a number in base ``2D + 1``, with the signal ``a_{-B}`` at bin ``-B`` as the
lowest digit:

```math
R = \sum_{b=-B}^{B} \left(a_b + D\right) (2D + 1)^{\,b + B}
```

The rule number ``R`` runs from ``0``, the base rule that signals ``-D`` at every bin, to
``(2D + 1)^{2B+1} - 1``, the base rule that signals ``D`` at every bin, and the rule number
``((2D + 1)^{2B+1} - 1)/2`` belongs to the base rule that signals Hold at every bin. With the largest
step ``D = 1`` and nine bins, ``B = 4``, there are ``3^9 = 19{,}683`` base rules, and the rule number
``9{,}841`` signals Hold at every bin; with ``D = 1`` and five bins, ``B = 2``, there are
``3^5 = 243`` base rules, and the rule number ``121`` signals Hold at every bin. With ``D = 2``, there
are ``5^9 = 1{,}953{,}125`` base rules of nine bins and ``5^5 = 3{,}125`` base rules of five bins, and
with five bins the rule number ``2{,}930`` gives the signals ``-2``, ``-1``, ``0``, ``1``, and ``2`` at
the bins ``-2`` to ``2``: the signal of that base rule equals the bin, so the base rule gives a signal of
a larger size at a bin farther from bin ``0``. One rule number gives a different base rule at a
different number of bins or a different largest step ``D``, so a rule number is stated together with the
number of bins and the largest step ``D``. Every rule number must fit in a 64-bit whole number, so the
number of bins is at most the largest odd number ``2B + 1`` with ``(2D + 1)^{2B+1} \le 2^{63} - 1``:
``39`` for ``D = 1``, ``27`` for ``D = 2``, ``21`` for ``D = 3``, and ``19`` for ``D = 4``. The
functions `rulesignals(R, bins, maxstep)` and `rulenumber(signals, maxstep)` convert between a rule
number ``R`` and its ``2B + 1`` signals, where `bins` is the number of bins ``2B + 1`` and `maxstep` is
the largest step ``D``, and the function `rulesignal(R, b, bins, maxstep)` returns the signal ``a_b`` of
the base rule at bin ``b``.

Four traits summarize a base rule: its mean signal, its signal slope, its Hold share, and its resting
signal. The mean signal of a base rule is the mean of its ``2B + 1`` signals ``a_b``, and the signal
slope of a base rule is the least-squares slope of its ``2B + 1`` signals ``a_b`` against the bin ``b``:

```math
\text{mean signal} = \frac{1}{2B + 1} \sum_{b=-B}^{B} a_b,
\qquad
\text{signal slope} = \frac{\sum_{b=-B}^{B} b\, a_b}{\sum_{b=-B}^{B} b^{2}} = \frac{3}{B (B + 1) (2B + 1)} \sum_{b=-B}^{B} b\, a_b
```

The divisor ``\sum_{b} b^{2} = B (B + 1) (2B + 1) / 3`` of the signal slope is ``60`` for nine bins and
``10`` for five bins. The Hold share of a base rule is the share of its ``2B + 1`` signals that are Hold,
and its resting signal is ``a_0``, the signal at bin ``0``. The traits are not divided by the largest
step ``D``, so the mean signal and the resting signal are numbers of colors from ``-D`` to ``D``. With
``D = 2`` and five bins, the base rule with rule number ``2{,}930`` has the mean signal ``0``, the signal
slope ``1``, the Hold share ``0.2``, and the resting signal ``0``. The function
`ruletraits(R, bins, maxstep)` returns the four traits of the base rule with rule number ``R``, the
number of bins `bins`, and the largest step `maxstep`.

A policy gives each middle color its own base rule. The policy ``\pi_i`` of the player in seat ``i``
holds one rule number ``R_{i,s}`` for each of the ``C - 2 = 2K - 1`` middle colors
``s = -K + 1, \dots, K - 1``, so a policy holds ``(2K - 1)(2B + 1)`` signals. The signal
``\pi_i(s, b)`` of the policy for middle color ``s`` and bin ``b`` is the signal of the base rule
``R_{i,s}`` at bin ``b``, and the base rules of every policy in a market have the largest step ``D`` of
the market. The four traits of a policy are the means of the traits of its ``2K - 1`` base rules, which
the function `policytraits(policy)` returns. Every player has a policy, and a step uses the policy
``\pi_i`` only when the player in seat ``i`` is social.

## The ladder and the news

At the start of step ``t``, a social player in seat ``i`` has the color ``s_i(t - 1)`` of the step
before. Under the fill rules `LimitPriceFill(tolerance)` and `ChanceFill(chance)`, a player whose order
waits in a queue waits with that order and keeps its color, which is an end of the ladder (see
[The fill rule and orders that wait](@ref)). Under the fill rule `FillAtAnyPrice()`, no player waits with
an order, even when its order is left in a queue. Every player at either end of the ladder who does not
wait with an order returns to color ``0``. A player at a middle color moves by the signal
``\pi_i(s_i(t - 1), b_i(t))`` of its policy for its own color and its bin: up by the size of a Buy
signal, not at all on the Hold signal, and down by the size of a Sell signal, except that a move that
would pass an end of the ladder stops at that end, so the color stays between ``-K`` and ``K``. With
``K = 2`` and the largest step ``D = 2``, a player at color ``0`` with the signal ``2`` moves to color
``2``, the Buy end, and a player at color ``1`` with the signal ``2`` also stops at color ``2``. With
``D = 1``, a move from a middle color goes one color at most and never passes an end of the ladder. The
color ``s_i'(t)`` before news is:

```math
s_i'(t) =
\begin{cases}
s_i(t - 1) & \text{if the player waits with an order}, \\
0 & \text{if } s_i(t - 1) = -K \text{ or } s_i(t - 1) = K \text{, and the player does not wait with an order}, \\
\max\left(-K,\, \min\left(K,\, s_i(t - 1) + \pi_i\left(s_i(t - 1),\, b_i(t)\right)\right)\right) & \text{otherwise.}
\end{cases}
```

News then moves the color ``s_i'(t)`` at random, except the color of a player who waits with an order.
With the news chance ``\nu`` (the setting `news`), the color ``s_i'(t)`` moves one color up with the
chance ``\nu / 2`` and one color down with the chance ``\nu / 2``, whatever the largest step ``D``, and is
then kept between ``-K`` and ``K``. News applies also to a player who has just returned to color ``0``
from an end. The color after news is the new color ``s_i(t)``, which sets the intention ``x_i(t)`` of the
step, except in a panic step: a social player in a seat of the panic group then moves to the Sell end
``-K``, whether or not it waits with an order (see [A forced panic](@ref)). The two players at the colors
``0`` and ``1`` in the example with ``K = 2`` and ``D = 2`` therefore intend to buy in step ``t`` when
neither news nor a panic moves them.

## The entry mix

Each new player draws its policy from the entry mix when it takes its seat. The entry mix draws the
``2B + 1`` signals of each base rule one bin at a time, from bin ``-B`` to bin ``B``, each independently
of the others, with one random number for each bin. For middle color ``s``, the chance of the signal
``a``, a whole number from ``-D`` to ``D``, at bin ``b`` is proportional to
``\exp\left(h_{s}\,(a/D) + J_{s}\,(b/B)\,(a/D) - \mu_{s}\,(|a|/D)\right)``, so that the chance is:

```math
p_s(a \mid b) =
\frac{\exp\left(h_{s}\,(a/D) + J_{s}\,(b/B)\,(a/D) - \mu_{s}\,(|a|/D)\right)}
{\sum_{a'=-D}^{D} \exp\left(h_{s}\,(a'/D) + J_{s}\,(b/B)\,(a'/D) - \mu_{s}\,(|a'|/D)\right)}
```

The three settings of middle color ``s`` are the lean ``h_s`` (the setting `lean`), the conformity
``J_s`` (the setting `conformity`), and the Hold preference ``\mu_s`` (the setting `hold`). A positive
lean ``h_s`` favors Buy signals, and a negative lean ``h_s`` favors Sell signals. A positive conformity
``J_s`` favors the signals that have the sign of the bin ``b``, so that the player moves with the traders
it follows, and a negative conformity ``J_s`` favors the signals of the opposite sign. A positive Hold
preference ``\mu_s`` favors the Hold signal and, with ``D \ge 2``, small signals over large ones. The
factor ``b/B`` runs from ``-1`` at bin ``-B`` to ``1`` at bin ``B``, so the conformity ``J_s`` acts with
the same strength at the end bins for every number of bins. The lean ``h_s`` and the conformity ``J_s``
multiply the factor ``a/D``, which runs from ``-1`` at the signal ``-D`` to ``1`` at the signal ``D``,
and the Hold preference ``\mu_s`` multiplies the factor ``|a|/D``, which runs from ``0`` at the Hold
signal to ``1`` at the signals ``-D`` and ``D``, so the three settings act with the same strength on the
largest signals ``-D`` and ``D`` for every largest step ``D``. Each setting is either one finite real
number, which every middle color uses, or a `Dict` with one finite real number for each middle color
``s``. With ``h_s = J_s = \mu_s = 0``, each of the ``2D + 1`` signals has the chance ``1/(2D + 1)`` at
every bin, so every one of the ``(2D + 1)^{2B+1}`` base rules is equally likely; this case is uniform
entry. With ``D = 2``, ``h_s = \mu_s = 0``, and ``J_s = 2``, the chances of the signals ``-2``, ``-1``,
``0``, ``1``, and ``2`` at the bin ``b = B`` are ``0.012``, ``0.032``, ``0.086``, ``0.234``, and
``0.636``, so the largest Buy signal ``2`` is the most likely signal at that bin. For any conformity
``J_s`` and Hold preference ``\mu_s``, a positive lean ``h_s`` gives the base rules drawn for middle color
``s`` a positive expected mean signal, and a negative lean ``h_s`` gives them a negative expected mean
signal.

The entry mix also holds the chance ``q`` (the setting `pricesensitive`) that a new player is
price-sensitive. A price-sensitive player draws a policy too, which a step does not use, so that every
entry takes the same number of random numbers, ``1 + (2B + 1)(2K - 1) + 2`` (see [Random streams](@ref)).
The players who start the market draw from the entry mix in the same way, at step ``0``. The function
`setentrymix!(market, mix)` replaces the entry mix between two runs: the players already in the seats
keep their policies, and every player who enters later draws from the new entry mix, which must have the
number of colors, the number of bins, and the largest step ``D`` of the market.

## Sums, bins, and rules in four cases

The counts of the model follow from the largest shown value ``S``, the colors from ``-K`` to ``K``, the
bins from ``-B`` to ``B``, the largest step ``D``, and the number of followed traders ``m``. The table of
this section gives the counts for four cases and in general. The earlier paper on a grid market, whose
code is at the tag `grid-market-v1` of the repository, studied a grid market with no ladder: each trader
read the intentions of its 4 neighbors on the grid, and one base rule turned their sum, one of 9 values,
into the next intention of the trader, Buy, Hold, or Sell, so that market had ``3^9`` base rules and no
largest step. The second case of the table is the market of the [Quick start](quickstart.md), whose
number of bins, largest step, reading, and fill rule are those of the CHEME 5800 L16a lecture.

| Case | ``S`` | ``K`` | ``B`` | ``D`` | Sums of a player who follows ``m`` traders | Bins | Base rules | Signals of a policy |
|:-----|:------|:------|:------|:------|:-------------------------------------------|:-----|:-----------|:--------------------|
| The grid market of the earlier paper (``m = 4``, no ladder) | 1 | | 4 | | 9 | 9 | 19,683 | 9 |
| The quick start (5 colors, nine bins, largest step 1, intentions read) | 1 | 2 | 4 | 1 | ``2m + 1`` | 9 | 19,683 | 27 |
| Five colors, five bins, largest step 1, colors read | 2 | 2 | 2 | 1 | ``4m + 1`` | 5 | 243 | 15 |
| Five colors, five bins, largest step 2, colors read | 2 | 2 | 2 | 2 | ``4m + 1`` | 5 | 3,125 | 15 |
| General | ``S`` | ``K`` | ``B`` | ``D`` | ``2 S m + 1`` | ``2B + 1`` | ``(2D + 1)^{2B+1}`` | ``(2K - 1)(2B + 1)`` |

The number of sums grows with the number of followed traders ``m``, while the number of bins, the number
of base rules, and the number of signals of a policy do not depend on ``m``. Players who follow different
numbers of traders therefore draw their base rules from the same set of base rules, and two such players
can hold the same base rule. Of the counts in the table, the largest step ``D`` changes only the number
of base rules, as the two cases with five colors and five bins show: a policy holds 15 signals under both
largest steps, and each signal has 3 possible values with ``D = 1`` and 5 possible values with ``D = 2``.

## Price-sensitive players

A price-sensitive player does not read the traders its seat follows. The player keeps a moving average
``\bar{P}_i`` of the dealer's price and a spread ``\sigma_i``, the average distance of the price from the
moving average ``\bar{P}_i``. Every player draws an averaging window ``w_i`` uniformly from the range of
the setting `windows` and a band width ``\beta_i`` uniformly from the range of the setting `bands` when it
enters, and a step uses them only when the player is price-sensitive. The moving average ``\bar{P}_i`` of
a new player starts at the dealer's price at entry, and its spread ``\sigma_i`` starts at 1% of the
dealer's price at entry. In each step ``t``, a price-sensitive player reads the dealer's price ``P`` at
the start of the step, the price after the fills of step ``t - 1``. The player updates its moving average
``\bar{P}_i`` first, and then its spread ``\sigma_i`` with the new moving average ``\bar{P}_i``:

```math
\bar{P}_i \leftarrow \bar{P}_i + \frac{P - \bar{P}_i}{w_i},
\qquad
\sigma_i \leftarrow \sigma_i + \frac{\lvert P - \bar{P}_i \rvert - \sigma_i}{w_i}
```

The player then acts with the activity chance ``\gamma`` (the setting `activity`). A player who acts
intends to buy when the price ``P`` is below its band, ``P < \bar{P}_i - \beta_i \sigma_i``, and intends
to sell when the price ``P`` is above its band, ``P > \bar{P}_i + \beta_i \sigma_i``. A player who does
not act, or who sees the price ``P`` inside its band, intends to hold. The moving average ``\bar{P}_i``
and the spread ``\sigma_i`` change in every step, whether or not the player acts.

## Orders and the queues

An order asks to buy or to sell one share, and carries a limit price that the fill rule sets (see
[The fill rule and orders that wait](@ref)). In step ``t``, the market visits the seats in a random
order, and the intention of each player becomes an order when the player can back it. A Buy intention
becomes a Buy order at the back of the buy queue when the player's cash is at least the dealer's price
``P``, and a Sell intention becomes a Sell order at the back of the sell queue when the player owns at
least one share. An intention that the player cannot back is rejected and places no order, and a Hold
intention places no order. Under the fill rules `LimitPriceFill(tolerance)` and `ChanceFill(chance)`, a
player who waits with an order places no new order, and its intention is not counted as rejected.

The two queues are first in, first out. An order placed at step ``t_0`` is canceled at step ``t`` when
``t - t_0 \ge \tau``, where ``\tau`` is the patience (the setting `patience`). The cancellation runs
after the new orders of the step join the queues and before any order trades, so an order can trade in
the ``\tau`` steps from ``t_0`` to ``t_0 + \tau - 1``.

After the cancellation, the Buy orders and the Sell orders that can trade at the dealer's price ``P``
under the fill rule trade with each other, one pair at a time, in their order of arrival, until the end
of one queue. An order that cannot trade is passed over and keeps its place in its queue. Under the fill
rule `FillAtAnyPrice()`, every order can trade, so the Buy order at the front of the buy queue and the
Sell order at the front of the sell queue trade with each other. Each trade moves one share from the
seller to the buyer, and the buyer pays the seller the dealer's price ``P``, which the trades between
players do not change. Before each trade, the market checks the two orders again. When both orders belong
to the same player, the older order is canceled, and only under `FillAtAnyPrice()` can a player hold two
orders. A Buy order whose player no longer has the cash ``P`` is removed and counted as rejected, and so
is a Sell order whose player no longer owns a share.

## The dealer

The dealer holds the cash ``W`` and the shares ``Q``, and it keeps the product ``WQ`` fixed. The
dealer's price is:

```math
P = \frac{W}{Q}
```

The dealer starts with ``Q_0 = d N`` shares, where ``d`` is the depth (the setting `depth`), and with
the cash ``W_0 = P_0 Q_0`` that makes its price equal to the starting price ``P_0`` (the setting
`price`). After the trades between players, the dealer fills the orders that are left, one share at a
time, up to ``\Lambda`` filled orders in a step, counted over Buy orders and Sell orders together. The
fill limit is ``\Lambda = \max\left(1, \operatorname{round}(\ell N)\right)``, where ``\ell`` is the fill
limit per trader (the setting `limit_per_trader`), so the fill limit ``\Lambda`` grows with the number of
traders ``N``. The dealer goes through the buy queue, front first, and then through the sell queue, front
first. The fill price is the dealer's price for one share, ``W / (Q - 1)`` for a Buy order and
``W / (Q + 1)`` for a Sell order, and the dealer passes over an order that cannot trade at its fill price
under the fill rule. Each fill keeps the product ``WQ`` fixed:

- For a Buy order, the dealer sells one share for ``W / (Q - 1)`` and then holds ``Q - 1`` shares. The
  dealer never sells its last share: when the dealer holds fewer than 2 shares, it stops filling orders
  for the step.
- For a Sell order, the dealer buys one share for ``W / (Q + 1)`` and then holds ``Q + 1`` shares.

A Buy order whose player cannot pay the fill price ``W / (Q - 1)`` is removed and counted as rejected,
and so is a Sell order whose player no longer owns a share. A rejected order does not count toward the
fill limit ``\Lambda``. The orders that the dealer does not fill wait in their queue for the next step.
The product ``WQ`` stays fixed, so the price ``P`` depends only on the dealer's shares ``Q``. With ``P``
and ``Q`` the price and the shares before the fills of a step, a net sale of ``k`` shares by the dealer,
a negative ``k`` when the dealer buys more shares than it sells, moves the price to:

```math
P' = P \left(\frac{Q}{Q - k}\right)^{2}
```

## The fill rule and orders that wait

The setting `fill` chooses the fill rule, which says when an order in a queue can trade, with another
player at the dealer's price ``P`` or with the dealer at the fill price. The fill rule has three values:

- Any price, `FillAtAnyPrice()`: every order can trade at any price, and a social player at an end of the
  ladder returns to color ``0`` in the next step whether or not its order filled. The market of the
  CHEME 5800 L16a lecture uses this fill rule.
- Limit price, `LimitPriceFill(tolerance)`, with the tolerance ``\delta \ge 0``: an order placed when the
  dealer's price is ``P`` carries the limit price ``L = P (1 + \delta)`` for a Buy order and
  ``L = P (1 - \delta)`` for a Sell order. A Buy order trades only at a price at or below its limit price
  ``L``, and a Sell order trades only at a price at or above its limit price ``L``. A Buy order can
  therefore trade with another player when ``L \ge P`` and with the dealer when ``W / (Q - 1) \le L``,
  and a Sell order can trade with another player when ``L \le P`` and with the dealer when
  ``W / (Q + 1) \ge L``. With the tolerance ``\delta = \infty``, the value `Inf`, every order can trade
  at any price.
- Fixed chance, `ChanceFill(chance)`, with the chance ``\varphi`` from ``0`` to ``1``: in each step,
  each order in a queue can trade with the chance ``\varphi``, whatever the price, decided by one draw
  for each order from the fill stream `fillrng`, which no other part of the market uses. The fixed chance
  is a control for the limit price: the chance ``\varphi`` can be set so that as many orders wait as
  under a limit price, and the wait does not depend on the price.

Under `FillAtAnyPrice()` and `ChanceFill(chance)`, an order carries no limit price that the fill rule
reads, and the market stores the limit price `Inf` for a Buy order and `-Inf` for a Sell order. Under
`FillAtAnyPrice()`, an order waits in its queue only when the dealer has filled ``\Lambda`` orders in the
step or holds fewer than 2 shares, and a player can hold several orders. Under
`LimitPriceFill(tolerance)` and `ChanceFill(chance)`, an order can also fail to fill because of the fill
rule and wait in its queue, and four rules tie a player to its order:

1. A player places a new order only when none of its orders waits in a queue, so a player has at most
   one order in the two queues. A player who cannot back its intention with cash or a share places no
   order, as under `FillAtAnyPrice()`.
2. A social player with an order in a queue stays at its end of the ladder, ``K`` or ``-K``, and shows
   that color and that intention in every step. Neither its base rules nor the news move that player.
   The exception is a panic step, in which a social player in a seat of the panic group moves to the Sell
   end ``-K``, and a Buy order of that player that waits in the buy queue is canceled (see
   [A forced panic](@ref)).
3. A social player returns to color ``0`` in the step after its order fills, after its order is removed
   because the player can no longer back the order, or after its order is canceled. An order is canceled
   when it has waited the patience ``\tau``, so no player waits longer than ``\tau`` steps.
4. A social player at an end of the ladder who placed no order, because the player could not back its
   intention, returns to color ``0`` in the next step.

The market checks whether a player can still back its order only when the order can trade, at the
dealer's price ``P`` in the trades between players and at the fill price in the dealer's fills. An order
that cannot trade therefore keeps its place in its queue even when its player can no longer back it,
until the order can trade and is removed as rejected, or has waited the patience ``\tau`` and is
canceled. The orders of a price-sensitive player follow the fill rule and rule 1, and a price-sensitive
player has no ladder, so rules 2 to 4 do not apply to that player.

Two properties follow from the limit price. With the tolerance ``\delta = 0``, the dealer fills no order,
because the fill price is always worse for the player than the dealer's price ``P``, so the players trade
only with each other and the price does not move. With a tolerance ``\delta > 0``, the Sell orders placed
in one step stop filling once the dealer's price has fallen by about the fraction ``\delta``, and the Buy
orders placed in one step stop filling once the price has risen by about the fraction ``\delta``, so the
orders placed in one step move the price by at most about the fraction ``\delta`` in that step.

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
setting `cash`), the starting shares (the setting `holdings`), the color ``0``, and no order in a queue.
The shown value of the seat is ``y_i(t) = 0``, so in step ``t + 1`` the followers of the seat read ``0``,
not the last intention or the last color of the player who left. The function
`setstartingbudget!(market, cash, holdings)` changes the starting cash and the starting shares between
two runs: the players already in the seats keep their cash and their shares, and every player who enters
later starts with the new values.

Under the exit rule `ExitWhenEmpty()`, the starting cash also sets an upper limit on how far an entry
mix that leans toward Buy can raise the dealer's price ``P``. A new player who takes a seat at the end
of step ``t`` with starting cash below the price ``P`` cannot back a Buy intention. The new player takes
part in step ``t + 1``, its first full step, and leaves at the end of step ``t + 1`` when its cash is
still below the price ``P`` after the fills, so it stays only if it sells a share in step ``t + 1`` or
the price ``P`` falls to its cash or below. The cash of a player grows only when the player sells a
share, so while the price ``P`` is above the starting cash, only the players who have sold shares can
buy. Two sets of four runs of 256 × 256 traders show the price leveling off below that limit. Each set
of four runs holds two runs on the preferential-attachment graph with `mean_followed = 4` and two runs on
the grid, and every run uses ``C = 5`` colors, nine bins, the largest step ``D = 1``, intentions read,
the bin rounding `RoundHalfTowardZero()`, the fill rule `FillAtAnyPrice()`, the conformity ``J_s = 0``
and the Hold preference ``\mu_s = 0`` at every middle color ``s``, and the news chance ``\nu = 0.01``.
With the starting cash `1000.0`, the starting shares `10`, and the chance ``q = 20/225``, the lean
``h_s = 0.5`` held for 10,000 steps raised the price above 332 in all four runs, to a peak between 338
and 341 about 5,000 to 6,500 steps into the lean, and the price then stayed near 332, one third of the
starting cash. With ``q = 0`` and new players who bring the starting cash `2000.0` and the starting
shares `10`, the lean ``h_s = 0.5`` held for 2,000 steps raised the price to between 950 and 1,039, about
half of that starting cash, and in three of the four runs the price stayed in that range for the last
280 to 430 steps of the lean. The price did not level off with every starting cash and starting shares: in four runs of
the same design with the starting cash `300.0`, the starting shares `3`, and ``q = 20/225``, the price
was still rising when the lean ``h_s = 0.5`` of 10,000 steps ended, with a median over the last 1,000
steps of 243.5 to 264.3, 81% to 88% of the starting cash.

## The order of a step

A step ``t`` runs eight parts, in this order:

1. Each social player forms its new color ``s_i(t)`` and its intention ``x_i(t)`` from the shown values
   ``y_j(t - 1)`` of the step before.
2. Each price-sensitive player forms its intention ``x_i(t)`` from the dealer's price ``P`` at the start
   of the step.
3. In a panic step under the fill rules `LimitPriceFill(tolerance)` and `ChanceFill(chance)`, the Buy
   orders of the players in the seats of the panic group are canceled (see [A forced panic](@ref)). Then
   the intentions that the players can back become orders at the backs of the two queues, with the seats
   visited in a random order, and under those two fill rules a player who waits with an order places no
   new order.
4. The orders that have waited ``\tau`` steps are canceled. Under the fill rule `ChanceFill(chance)`, each
   order left in the two queues then takes one draw from the fill stream, which says whether the order can
   trade in this step.
5. The Buy orders and the Sell orders that can trade under the fill rule trade with each other at the
   dealer's price ``P``, in their order of arrival.
6. The dealer fills up to ``\Lambda`` of the orders that are left and can trade under the fill rule at
   the fill price, and its price ``P`` moves.
7. The shown values ``y_i(t)`` of the step become the values that the followers read in step ``t + 1``,
   in place of the shown values ``y_i(t - 1)``.
8. The exit rule marks the players who leave, a new player takes each of their seats, and the shown value
   ``y_i(t)`` of each seat of a player who leaves becomes ``0``. The orders of the players who left are
   removed from the two queues.

Every social player reads the shown values ``y_j(t - 1)`` of the step before, and every price-sensitive
player reads the same price ``P``, so in parts 1 and 2 no player reads a color or an intention formed
earlier in the same step. The function `step!(market, t)` runs one step, and the function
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
players, social and price-sensitive. Under the fill rules `LimitPriceFill(tolerance)` and
`ChanceFill(chance)`, a player has at most one order in the two queues, so the lengths of the two queues
count the players whose orders wait at the end of the step. The columns of one row describe the market at
two moments. The Buy share, the Sell share, the counts of social players at each color, and the number of
social players in the seats of the panic group describe the players who held the seats during the step,
counted before any player leaves, so a player who sells its last share and leaves at the end of the step
still counts in that step. The shares of players who can buy and who can sell, the number of
price-sensitive players, and the trait means describe the market at the end of the step, after new
players are seated.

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

The market draws its random numbers from seven separate streams, each a seeded random number generator
held in a field of the market. The attention stream `attentionrng` decides whether a social player looks
at each trader it follows, the news stream `newsrng` gives the news, the activity stream `pricerng`
decides whether a price-sensitive player acts, and the order stream `orderrng` shuffles the seats before
their intentions become orders. The entry stream `entryrng` gives each new player the draws that decide
whether it is price-sensitive, its policy, its averaging window, and its band width. Under the exit rule
`RandomTurnover(chance)`, the turnover stream `turnoverrng` gives the draw that decides whether the
player in each seat leaves, and under the fill rule `ChanceFill(chance)`, the fill stream `fillrng` gives
the draw that decides whether each order in a queue can trade in the step. The setting `seed` of the
market seeds a master generator, which seeds the attention, news, activity, order, turnover, and fill
streams and gives the entry seed `entryseed`. Before each entry, the market reseeds the entry stream from
three numbers: the entry seed, the seat, and the step of the entry. The social graph is built from its
own setting `seed`.

The draws follow a fixed pattern. In every step, each seat takes its attention draws, its news draw, and
its activity draw, whatever player the seat holds and whether or not the player waits with an order, and
the shuffle takes ``N - 1`` draws. Under the exit rule `RandomTurnover(chance)`, each seat also takes one
turnover draw in every step. Under the fill rule `ChanceFill(chance)`, each order in the two queues takes
one fill draw in every step, after the orders that have waited ``\tau`` steps are canceled, so the number
of fill draws in a step depends on the number of orders in the queues. Two runs on the same social graph
with the same seed therefore draw the same random numbers from the attention, news, activity, and order
streams in every step, whatever other settings the two runs differ in, and from the turnover stream when
both runs use the exit rule `RandomTurnover(chance)`. Each entry takes ``1 + (2B + 1)(2K - 1) + 2`` draws
from the entry stream, whether the new player is social or price-sensitive: one draw for whether it is
price-sensitive, ``2B + 1`` draws for each of its ``2K - 1`` base rules, one draw for its averaging
window, and one draw for its band width. The draws of a new player depend only on the entry seed, its
seat, and its step. A seat that changes players at the same step in two runs with the same seed and the
same entry mix, which fixes the number of colors ``C``, the number of bins ``2B + 1``, and the largest
step ``D``, therefore gets two new players that agree in whether they are price-sensitive and in their
policies, whatever happened at the other seats. With the same settings `windows` and `bands`, the two new
players also have the same averaging window and the same band width.

The same settings and the same seeds give the same run on the version of Julia recorded in the file
`Manifest.toml` of the repository, Julia 1.12.7. Another version of Julia can draw different random
numbers from the same seeds, and then builds a different social graph and runs a different market. A
later study that needs the same social graph reads it back with `loadgraph(path)` from the file that
`savegraph(path, graph)` wrote.

## A forced panic

The function `simulate(...)` can force a panic. The keyword `panicgroup` of `simulate(...)` takes a list
of seats, the panic group, and the keyword `panicsteps` takes a list of steps, the panic steps. In each
panic step, a social player in a seat of the panic group moves to the Sell end ``-K`` after the ladder
and the news, whether or not it waits with an order, and a price-sensitive player in a seat of the
panic group intends to sell, so the player in every seat of the panic group intends to sell. Under the
fill rules `LimitPriceFill(tolerance)` and `ChanceFill(chance)`, a Buy order that a player in a seat of
the panic group has waiting in the buy queue is canceled in a panic step, before the new orders of the
step are placed, so that the player can place a Sell order, and a Sell order of that player keeps
waiting. A player who owns no share cannot back its Sell intention, and the intention is rejected. The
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
| | `seed` | `MySocialGraphModel`, `MySocialMarketModel` | the seed of the graph, and the seed of the master generator of the market, from which the seven random streams of the market take their seeds |
| ``C`` | `colors` | `MyEntryMixModel`, `MySocialMarketModel` | the number of colors, ``C = 2K + 1``, an odd number at least ``3`` |
| ``2B + 1`` | `bins` | `MyEntryMixModel`, `MySocialMarketModel` | the number of bins, an odd number at least ``3``, and at most ``39`` for ``D = 1``, ``27`` for ``D = 2``, ``21`` for ``D = 3``, ``19`` for ``D = 4``, and fewer for a larger ``D`` |
| ``D`` | `maxstep` | `MyEntryMixModel`, `MySocialMarketModel` | the largest step, the largest number of colors that a base rule moves a social player in one step, a whole number from ``1`` to ``2K - 1`` |
| ``h_s`` | `lean` | `MyEntryMixModel` | the lean of middle color ``s`` |
| ``J_s`` | `conformity` | `MyEntryMixModel` | the conformity of middle color ``s`` |
| ``\mu_s`` | `hold` | `MyEntryMixModel` | the Hold preference of middle color ``s`` |
| ``q`` | `pricesensitive` | `MyEntryMixModel` | the chance that a new player is price-sensitive |
| ``P_0`` | `price` | `MyDealerModel` | the starting price of the dealer |
| ``d`` | `depth` | `MyDealerModel` | the starting shares of the dealer per trader |
| ``\ell`` | `limit_per_trader` | `MyDealerModel` | the fill limit per trader, so that ``\Lambda = \max(1, \operatorname{round}(\ell N))`` |
| ``\nu`` | `news` | `MySocialMarketModel` | the news chance |
| ``\tau`` | `patience` | `MySocialMarketModel` | the number of steps after which an order is canceled |
| ``\gamma`` | `activity` | `MySocialMarketModel` | the chance that a price-sensitive player acts in a step |
| ``w_i`` | `windows` | `MySocialMarketModel` | the shortest and the longest averaging window, in steps |
| ``\beta_i`` | `bands` | `MySocialMarketModel` | the narrowest and the widest band width |
| | `cash` | `MySocialMarketModel` | the starting cash of each new player |
| | `holdings` | `MySocialMarketModel` | the starting shares of each new player |
| | `exitrule` | `MySocialMarketModel` | the exit rule: `NoExit()`, `ExitWhenEmpty()`, or `RandomTurnover(chance)` |
| | `rounding` | `MySocialMarketModel` | the bin rounding: `RoundHalfTowardZero()`, `RoundHalfDown()`, or `RoundHalfAwayFromZero()` |
| ``S`` | `reading` | `MySocialMarketModel` | what a social player reads from the traders it follows: `ReadIntentions()`, with the largest shown value ``S = 1``, or `ReadColors()`, with ``S = K`` |
| ``\delta``, ``\varphi`` | `fill` | `MySocialMarketModel` | the fill rule: `FillAtAnyPrice()`, `LimitPriceFill(tolerance)` with the tolerance ``\delta``, or `ChanceFill(chance)` with the chance ``\varphi`` |
