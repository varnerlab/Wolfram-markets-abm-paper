# A general ladder, general bins, and orders that wait in the social-graph market (design, 2026-12-11)

This document generalizes two parts of the model that the package `SocialGraphMarkets` implements, the
number of colors of the ladder and the number of bins of a base rule, and adds orders that can fail to
fill. The model of the package is stated in section 5 of the design of 2026-12-09,
`2026-12-09-social-graph-market-studies-design.md`. This document changes the bin, the base rule, what a
trader reads from the traders that it follows, and when an order fills. Every other part of that model
stays as section 5 of the design of 2026-12-09 states it, and this document plans no study and no figure.

The author decided eight things on 2026-12-11, and every other statement of this document is my proposal
until the author approves it:

1. The number of colors and the number of bins are settings of the model.
2. The studies of the paper use 5 colors and 5 bins.
3. The number of traders that a trader follows comes from the social graph, and no formula assumes a
   fixed number of followed traders.
4. A trader reads the colors of the traders that it follows, so the ladder is no longer hidden.
5. A trader at an end of the ladder submits an order and returns to color $0$ in the next step.
6. The studies with colors read send a half away from bin $0$ (section 3.4).
7. An order can fail to fill, as a limit order fails to fill when the price moves away from its limit. A
   trader whose order has not filled stays at its end of the ladder. The model uses a limit price with a
   tolerance, and a fixed chance of a fill is the control (section 3.8).
8. A trader who cannot back an order with cash or a share submits no order, so that trader never waits.

## 1. Intent

The package fixes the number of bins at nine, and a trader reads only the Buy, Hold, or Sell intention
of each trader that it follows. The nine bins come from the grid market of the previous paper, in which
every trader read four neighbors that each showed one of three intentions, so the sum of the four
intentions had nine possible values and a rule had one entry for each value. On a social graph the
number of followed traders differs from trader to trader, so the nine bins are a choice and not a
consequence of the model. The author asked for the definitions in general, with the ladder and the
number of bins free, so that the choice is stated and can be changed.

The second change concerns the order of a trader at an end of the ladder. In the package now, that
trader returns to color $0$ after one step whatever happened to its order, so the traders who follow that
trader read its end color for one step. The author asked for an order that can fail to fill, as a limit
order does, so that a trader whose order has not filled stays at its end of the ladder and the traders
who follow that trader keep reading that color. The cause of the longer stay is then inside the market,
and no outside event sets the length of the stay.

**Goals.**

- The half-width $K$ of the ladder and the half-width $B$ of the bins are settings, and every formula of
  the model is stated for general $K$, general $B$, and a general number of followed traders $m_i$.
- A setting chooses whether a trader reads the colors or the intentions of the traders that it follows.
- A setting chooses when an order can fill: at any price, inside a limit price, or with a fixed chance.
- With nine bins, with intentions read, and with every order able to fill at any price, the package gives
  exactly the results that it gives now.

**Non-goals.**

- A change to the budgets, the exit rules, the price that the dealer sets, or how a price-sensitive
  player forms its intention.
- The episodes of the uncommitted revision of 2026-12-11 of the design of 2026-12-09. This document uses
  no part of that revision, and that revision stays unapproved.
- The choice of the base rules that the traders of a study use, and the studies and figures of the paper.

**Anti-goals.**

- A function that assumes nine bins, or a number of followed traders, without taking that number as an
  argument or reading that number from the market.
- A change in any result of the package at nine bins, with intentions read and with every order able to
  fill at any price.

## 2. Approaches

A base rule is a table, and the table needs an index whose range is the same for every trader. The sum
that a trader reads cannot be that index, because the range of the sum grows with the number of traders
that the trader follows. Three approaches give a trader a rule that works for every number of followed
traders.

| Approach | A rule is | Cost |
|---|---|---|
| A. Bins on the scaled average | one signal for each of $2B+1$ bins | sums that fall in one bin use the same signal |
| B. One entry for each possible sum | one signal for each of the $2Km_i+1$ sums | the size of a rule differs from trader to trader, so two traders cannot use the same rule |
| C. Thresholds on the average | two numbers, a lower and an upper threshold | a rule is no longer a table with a rule number, and no rule can signal Sell when most followed traders lean toward Buy |

The author chose approach A on 2026-12-11 by asking for its general form in writing. Approach A keeps
the rule numbers and the policies of the package, and the number of bins states how finely a rule
distinguishes the average of the traders that a trader follows. Approach A contains the grid market of
the previous paper as the case in which a bin equals a sum (section 3.3).

### 2.1 Approaches to an order that does not fill

The author asked on 2026-12-11 for an order that can fail to fill, with the trader staying at its end of
the ladder until the order fills, and described the unfilled order as a limit order that does not fill.
Three approaches give an order that waits.

| Approach | An order fails to fill when | The setting |
|---|---|---|
| A. Fixed chance | a draw says so, whatever the price | the chance of a fill in a step |
| B. Limit price | the price has moved past the limit price of the order | the tolerance |
| C. The dealer's limit | the dealer has filled its limit of orders in the step | the dealer's limit, which the package has now |

The author chose approach B as the model and approach A as its control on 2026-12-11. Approach B is the
only one of the three in which the price decides whether an order fills, so approach B lets the price
act on what the traders show each other. Approach C stays in the package as it is, and the saved runs
of the pilots never reached the dealer's limit.

## 3. Definitions

### 3.1 The color, the intention, and the value that a trader shows

Each social trader $j$ has a color $z_j$, a whole number from $-K$, the Sell end of the ladder, to $K$,
the Buy end, so the ladder has $2K+1$ colors. The intention $a_j$ of a social trader is Buy ($1$) at
color $K$, Sell ($-1$) at color $-K$, and Hold ($0$) at every other color. The traders who follow trader
$j$ read the shown value $y_j$ of trader $j$ from the last step, and a setting chooses the shown value:

- **Colors read.** The shown value is the color, $y_j = z_j$, and the largest shown value is $S = K$.
- **Intentions read.** The shown value is the intention, $y_j = a_j$, and the largest shown value is
  $S = 1$. This case is the model of the package now.

A price-sensitive player has an intention and no ladder. When colors are read, the shown value of a
price-sensitive player is the color of the end that matches its intention, $y_j = K a_j$ (my proposal).
A new player in a seat shows $0$ in its first step under both settings, as a new player shows Hold now.

### 3.2 The sum and the bin

Trader $i$ follows the traders in its follow list $F_i$, and the number of followed traders $m_i$ is the
length of the follow list $F_i$. The social graph sets $m_i$: every trader of the grid follows 4 traders,
every trader of the small-world graph follows the same number of traders, and $m_i$ differs from trader
to trader on the random graph and on the preferential-attachment graph. In each step, trader $i$ looks at
each followed trader $j$ with the chance of the attention weight of the link from $i$ to $j$, and the sum
$c_i$ adds the shown values of the followed traders that trader $i$ looks at:

$$c_i = \sum_{j \in F_i} \xi_{ij}\, y_j ,$$

where $\xi_{ij}$ is $1$ when trader $i$ looks at trader $j$ in the step and $0$ otherwise. The sum $c_i$
is a whole number from $-Sm_i$ to $Sm_i$, so the sum $c_i$ has $2Sm_i+1$ possible values. The scaled
average $x_i = c_i/(Sm_i)$ lies between $-1$ and $1$ for every trader, whatever the number of followed
traders $m_i$ and whatever the largest shown value $S$. A followed trader that trader $i$ does not look
at adds $0$ to the sum $c_i$ and still counts in $m_i$, as in the package now.

The bins are the whole numbers from $-B$ to $B$, so a rule has $2B+1$ bins. The bin of trader $i$ is the
scaled average $x_i$ on a scale from $-B$ to $B$, rounded to a whole number:

$$b_i = \operatorname{round}\!\left(\frac{B\,c_i}{S\,m_i}\right).$$

Bin $b$ therefore holds every scaled average $x_i$ from $(b-\tfrac12)/B$ to $(b+\tfrac12)/B$, and the two
end bins $-B$ and $B$ are half as wide as the other bins. A trader who follows no one, $m_i = 0$, has
bin $0$, as in the package now. With colors read and $B = K$, the bin is the average color $c_i/m_i$ of
the followed traders, rounded to a whole color.

### 3.3 Sums that share a bin

The bin maps the $2Sm_i+1$ possible sums of trader $i$ to the $2B+1$ bins. The possible values of
$B\,c_i/(Sm_i)$ are $B/(Sm_i)$ apart, which gives three cases:

- **$Sm_i > B$.** Several sums share a bin, about $Sm_i/B$ sums for each bin other than the two end bins.
  Traders whose sums differ and fall in one bin use the same signal of their rules.
- **$Sm_i = B$.** The bin equals the sum, $b_i = c_i$, and no two sums share a bin. The grid market of the
  previous paper is this case, with intentions read ($S = 1$), four neighbors ($m_i = 4$), and $B = 4$.
- **$Sm_i < B$.** No two sums share a bin, and trader $i$ can never reach some bins. A trader with
  $Sm_i = 1$ and $B = 2$ reaches only the bins $-2$, $0$, and $2$.

Every trader who follows at least one trader can reach every bin when $S \ge B$. The author's setting
for the studies, colors read with $K = 2$ and $B = 2$, satisfies this condition, and a trader who follows
$m_i$ traders then has $4m_i+1$ possible sums in $5$ bins.

### 3.4 Ties

The value $B\,c_i/(Sm_i)$ is exactly halfway between two whole numbers when $2B\,c_i/(Sm_i)$ is an odd
whole number, and the bin rounding says which way such a value goes. The package has two bin roundings:
`RoundHalfTowardZero()`, which sends a half toward bin $0$, and `RoundHalfDown()`, which sends a half
toward the Sell end. This design adds a third bin rounding, `RoundHalfAwayFromZero()`, which sends a half
away from bin $0$. With colors read, $K = 2$, and $B = 2$, a half can occur for every trader who follows
an even number of traders and for no other trader. The bin rounding therefore matters on the grid, where
the two bin roundings of the package give the same bins now. A trader who follows four traders, one of
them at the Buy end and three at color $0$, has the value $0.5$: the bin is $0$ with a half toward bin
$0$ and $1$ with a half away from bin $0$.

### 3.5 Base rules and policies

A base rule gives one signal $a_b$ for each bin $b$ from $-B$ to $B$: Buy ($1$), Hold ($0$), or Sell
($-1$). The rule number reads the signals as the digits of a number in base 3, with the signal at bin
$-B$ as the lowest digit:

$$R = \sum_{b=-B}^{B} (a_b + 1)\, 3^{\,b+B}.$$

The number of base rules is $3^{2B+1}$, and the rule numbers run from $0$ to $3^{2B+1}-1$. With $B = 4$,
the rule number $R$ is the rule number of the package now, so the 19,683 rule numbers of the package
keep their meaning at nine bins. A rule number means a different rule at a different number of bins,
so a rule number is always stated together with the number of bins.

A policy holds one base rule for each middle color $s$ from $-K+1$ to $K-1$, so a policy holds $2K-1$
base rules and $(2K-1)(2B+1)$ signals. In a step, a social trader at a middle color $s$ moves to the
color $s + a^{(s)}_{b_i}$, where $a^{(s)}_{b}$ is the signal at bin $b$ of the base rule for color $s$,
and a social trader at color $K$ or $-K$ returns to color $0$. The news, the panic group, and the rule
that a trader intends to buy at color $K$ and to sell at color $-K$ stay as they are in the package.

### 3.6 Traits and the entry mix

The four traits of a base rule keep their definitions, with the number of bins general. The mean signal
is $\sum_b a_b/(2B+1)$, the Hold share is the share of the $2B+1$ signals that are Hold, and the resting
signal is the signal $a_0$ at bin $0$. The signal slope is the least-squares slope of the signals against
the bin, $\sum_b b\,a_b / \sum_b b^2$, with $\sum_b b^2 = B(B+1)(2B+1)/3$, which is $60$ for $B = 4$ and
$10$ for $B = 2$.

The entry mix draws the signals of a base rule one bin at a time, from bin $-B$ to bin $B$. For middle
color $s$ and bin $b$, the chance of signal $a$ is proportional to
$\exp\!\big(h_s a + J_s (b/B)\, a - \mu_s |a|\big)$, where $h_s$ is the lean, $J_s$ is the conformity, and
$\mu_s$ is the Hold preference of middle color $s$. The entry of a new player uses
$1 + (2B+1)(2K-1) + 2$ random numbers, which is the count of the package now at $B = 4$.

### 3.7 Three cases

| Case | $S$ | $K$ | $B$ | Sums of a trader who follows $m$ | Bins | Base rules | Signals of a policy |
|---|---|---|---|---|---|---|---|
| Grid market of the previous paper ($m = 4$, no ladder) | 1 | | 4 | 9 | 9 | 19,683 | 9 |
| Pilots of 2026-12-10 (5 colors, intentions read) | 1 | 2 | 4 | $2m+1$ | 9 | 19,683 | 27 |
| Studies of the paper (colors read) | 2 | 2 | 2 | $4m+1$ | 5 | 243 | 15 |
| General | $S$ | $K$ | $B$ | $2Sm+1$ | $2B+1$ | $3^{2B+1}$ | $(2K-1)(2B+1)$ |

### 3.8 Orders that wait

In the package now, a social trader at color $K$ or $-K$ returns to color $0$ in the next step whatever
happened to its order, and in the saved runs of the pilots every order filled in the step in which the
order was placed. The fill rule, a new setting of the market, says when an order can fill, and the fill
rule has three values:

- **Any price.** Every order can fill at any price, and a social trader at color $K$ or $-K$ returns to
  color $0$ in the next step whether or not its order filled. This value is the model of the package now.
- **Limit price,** with the tolerance $\delta \ge 0$. An order placed when the dealer's price is $P$
  carries a limit price $L$: $L = P(1+\delta)$ for a Buy order and $L = P(1-\delta)$ for a Sell order. A
  Buy order trades only at a price at or below its limit price $L$, and a Sell order trades only at a
  price at or above its limit price $L$.
- **Fixed chance,** with the chance $\varphi$. An order carries no limit price. In each step, each order in
  a queue can trade with the chance $\varphi$, decided by one draw for each order from a random stream
  that no other part of the market uses. The fixed chance is the control of the limit price: the chance
  $\varphi$ can be set so that as many orders wait as under a limit price, and the wait does not depend on
  the price.

Under the limit price and under the fixed chance, four rules tie a player to its order:

1. A player places a new order only when none of its orders waits in a queue. A player who cannot back
   its intention with cash or a share places no order, as in the package now.
2. A social trader with an order in a queue stays at its color $K$ or $-K$ and shows that color and that
   intention in every step. Neither its base rules nor the news move that trader.
3. A social trader returns to color $0$ in the step after its order fills, after its order is removed
   because the trader can no longer back the order, or after its order is canceled. An order is canceled
   when it has waited the number of steps of the `patience` setting, as in the package now, so no trader
   waits longer than that number of steps.
4. A social trader at color $K$ or $-K$ who placed no order, because the trader could not back the order,
   returns to color $0$ in the next step.

A trader of the panic group moves to the Sell end as in the package now, and a Buy order of that trader
in the buy queue is canceled (my call). The orders of a price-sensitive player follow the same fill rule
and rule 1, and a price-sensitive player has no ladder, so rules 2 to 4 do not apply to that player.

The orders trade in the two stages of the package now. In the first stage, players trade with each other
at the dealer's price $P$ of the step: a Buy order can trade when $L \ge P$ and a Sell order when
$L \le P$ under the limit price, and when its draw allows under the fixed chance. The orders that can
trade pair off in their order of arrival, and an order that cannot trade is passed over and keeps its
place in its queue. In the second stage, the dealer goes through the orders that are left, the buy queue
first and then the sell queue, and fills at most its limit of orders. The dealer fills a Buy order at
the price $W/(Q-1)$ only when $W/(Q-1) \le L$ and a Sell order at the price $W/(Q+1)$ only when
$W/(Q+1) \ge L$, where $W$ is the dealer's cash and $Q$ is the dealer's shares, and passes over every
other order.

Two properties follow from these rules. With the tolerance $\delta = 0$, the dealer fills no order,
because the dealer's price for one share is always worse for the player than the dealer's price $P$, so
players trade only with each other and the price does not move. With a tolerance $\delta > 0$, the Sell
orders placed in one step stop filling once the price has fallen by about the tolerance $\delta$, and the
Buy orders once the price has risen by about the tolerance $\delta$, so the orders of one step move the
price by at most about the tolerance $\delta$ in that step.

## 4. Settings

| Setting | Where | Values | State |
|---|---|---|---|
| `colors` | policy, entry mix, market | an odd number at least `3`; $K$ is `div(colors - 1, 2)` | exists |
| `bins` | policy, entry mix, market | an odd number from `3` to `39`; $B$ is `div(bins - 1, 2)` | new |
| `reading` | market | `ReadIntentions()` or `ReadColors()` | new |
| `rounding` | market | `RoundHalfTowardZero()`, `RoundHalfDown()`, or `RoundHalfAwayFromZero()` | one new value |
| `fill` | market | `FillAtAnyPrice()`, `LimitPriceFill(tolerance)`, or `ChanceFill(chance)` | new |

The upper limit of `39` bins keeps every rule number inside a 64-bit whole number. The market builder
and the function `setentrymix!(...)` reject an entry mix whose number of bins differs from the number of
bins of the market, as both reject an entry mix with a different number of colors now.

The tolerance of `LimitPriceFill(tolerance)` is a number `0` or more, and `Inf` is allowed. The chance of
`ChanceFill(chance)` is a number from `0` to `1`. Every setting of the package is a required field of the
settings that a builder receives, and the three new settings are required fields too (my call). Each call
of a builder in the tests and in the `studies` folder therefore gains `bins = 9`,
`reading = ReadIntentions()`, and, for the market builder, `fill = FillAtAnyPrice()`, and no expected
number of a test changes.

The settings of a study in `studies/src/Settings.jl` hold names as text, because each saved case writes
its settings to the file `settings.toml`. The baseline settings of the pilots gain `bins = 9`,
`reading = "intention"`, and `fill = "any"`, so the pilots of 2026-12-10 still run the market that they
ran. The `fill` setting of a study is `"any"`, `"limit"`, or `"chance"`, and the settings of a study
gain the two numbers `tolerance` and `fillchance`, which the fill rules `"limit"` and `"chance"` use.
The `reading` setting of a study is `"intention"` or `"color"`, and the `rounding` setting of a study
gains the name `"away"` beside `"zero"` and `"down"`. A study of the paper sets `colors = 5`,
`bins = 5`, `reading = "color"`, `rounding = "away"`, and `fill = "limit"` in its own settings. The file
`settings.toml` of a saved case therefore states the number of bins of its rule numbers, and a case
saved before this change, whose file `settings.toml` has no `bins` entry, no `reading` entry, and no
`fill` entry, has nine bins with intentions read and every order able to fill at any price. The files
that the functions `saverun(...)` and `savegraph(...)` write do not change.

## 5. Changes in the package

- **Rules.** The functions `rulesignals(...)`, `rulesignal(...)`, `ruletraits(...)`, and the policy
  builder take the number of bins, and the function `rulenumber(...)` takes the number of bins from the
  number of signals that it receives. No function keeps a form that assumes nine bins (my call), so the
  calls in the tests, the studies, and the documentation gain the number of bins.
- **The two tables of all rules.** The package builds a table of the signals and a table of the traits of
  all 19,683 base rules when the package loads. A table of all base rules is not possible for a general
  number of bins, because 15 bins give 14,348,907 base rules. The two tables go away, and the rule numbers
  of each seat, which the market holds now, stay the only stored form of the base rules of a player (my
  call). A step reads a signal from a rule number as one base-3 digit, and the traits of a seat are
  computed from its rule numbers when a function asks for them. A test or a study that writes a rule
  number into a seat of a market, as `test/test_intentions.jl` does, therefore changes the rule that the
  next step uses, with no second copy to update.
- **The bin.** The function `neighborhoodbin(...)` takes the sum $c_i$, the largest possible sum $Sm_i$,
  the half-width $B$, and the bin rounding. The function computes the bin in whole numbers, with no
  floating-point division, so a half is always detected exactly. The two formulas of the package now are
  the case $B = 4$ and $S = 1$ of the general formulas.
- **The step.** The market gains the shown colors of the last step, one entry for each seat, beside the
  intentions of the last step. A social trader sums the shown colors or the intentions of the last step
  according to the `reading` setting. Every other part of the step, and the order and the number of the
  random draws of a step, stay as they are.
- **Orders.** An order gains its limit price, and the market gains the fill rule and, for each seat,
  whether an order of the player in that seat waits in a queue. The functions that place, match, and fill
  the orders follow section 3.8, and the function that forms the colors of the social traders keeps a
  trader with a waiting order at its color. The market builder takes a seventh number from the master
  generator, after the six numbers that it takes now, as the seed of the random stream of the fixed
  chance, so the six streams of the package now do not change. The record of a run needs no new column:
  under the limit price and the fixed chance a player has at most one order in a queue, so the columns
  `buyqueue` and `sellqueue` of the record count the players with an order waiting at the end of each
  step.
- **Entry.** A new player draws $2B+1$ signals for each of its $2K-1$ base rules, in the order of
  section 3.6, and shows $0$ in its first step.
- **Bin shares.** The function `binshares(...)` returns $2B+1$ shares and uses the shown values of the
  `reading` setting. The table of bin shares that the functions `runcase(...)` and `loadcase(...)` of
  `studies/src/Runs.jl` write and read has the nine columns `sell4` to `buy4` and the column `nonzero`,
  one minus the share at bin $0$. The table takes its columns from the number of bins, `sell` and `buy`
  with the distance of the bin from bin $0$, so a nine-bin case keeps its column names and the saved
  cases of the pilots still load.
- **Documentation.** The docstrings, `README.md`, and the pages in `docs/src` state the model for general
  $K$ and $B$ and give nine bins with intentions read as the model of the L16a lecture. The published site
  changes only when the author asks for a push.

## 6. Tests

- **Unchanged results.** Every test of the package and of the `studies` folder passes with no change to
  an expected number. Before any change to the package, a short run with a fixed seed is recorded at the
  commit `c329038`: its record, its color counts, and the colors, cash, shares, and rule numbers of every
  seat at its last step. After the change, the same run with `bins = 9`, `reading = ReadIntentions()`, and
  `fill = FillAtAnyPrice()` gives the same values, compared entry by entry.
- **The bin.** The bin is checked against the definition of section 3.2 for every possible sum, for
  several values of $S$, $B$, and $m_i$, with exact fractions. The checks include the three cases of
  section 3.3 ($Sm_i > B$, $Sm_i = B$ with $b_i = c_i$, and $Sm_i < B$ with the bins that cannot be
  reached), a half under each of the three bin roundings, and $m_i = 0$.
- **Rules.** The rule number and the signals convert both ways for 3, 5, 9, and 15 bins, the number of
  base rules is $3^{2B+1}$, and the traits of chosen rules at 5 bins match values computed by hand.
- **The entry mix and entry.** The chances have one row for each of the $2B+1$ bins and sum to $1$ at
  each bin, and an entry uses $1 + (2B+1)(2K-1) + 2$ random numbers.
- **A step with colors read.** On a graph built by hand, with every attention weight $1$ and no news, one
  step gives the colors computed by hand, including a trader who follows a price-sensitive player and a
  trader who follows a new player.
- **Orders that wait.** On a market built by hand under the limit price: a Sell order whose limit price is
  above the dealer's price for one share stays in the sell queue; its trader stays at color $-K$, shows
  color $-K$, and places no second order; the order fills in a later step in which the price is back
  inside the limit price, and the trader returns to color $0$ in the step after the fill; an order that
  has waited the number of steps of the `patience` setting is canceled, and its trader returns to color
  $0$ in the next step; a trader who cannot back its order places no order and returns to color $0$; an
  order that is passed over keeps its place in its queue; with the tolerance `0` the dealer fills no
  order. Under the fixed chance: with the chance `1` a run gives the same values as the limit price with
  the tolerance `Inf`, with the chance `0` no order fills and every order is canceled, and a step takes
  one draw for each order in a queue.
- **Rejected settings.** A negative tolerance, a chance outside `0` to `1`, an even number of bins, fewer
  than 3 bins, more than 39 bins, an entry mix with a different number of bins, a rule number outside $0$
  to $3^{2B+1}-1$, and a bin outside $-B$ to $B$ each raise an `ArgumentError`.

## 7. What the throwaway check of 2026-12-11 found

A throwaway script, not part of the package, ran the fill rules of section 3.8 before this design was
written. The numbers of this section are from that script, and none of them is a result of the paper.
Each market had 4,096 traders, 5 colors, 5 bins, colors read, a half sent away from bin $0$, and players
who leave when empty, and each setting had 3 runs of 3,000 steps, of which the last 2,500 steps were
measured. The policies were drawn in two ways: with every signal equally likely, and with the conformity
$J = 2$ at every middle color, which makes a drawn signal tend to move a trader toward the traders that
the trader follows. The conformity $J$ came from the design of 2026-12-09 and not from the author.

On the grid, with the conformity $J = 2$:

| Fill rule | Orders filled in the step of placing | Traders with an order waiting | Lowest and highest price |
|---|---|---|---|
| Any price | 100% | 0% | 88 to 104 |
| Limit price, $\delta = 0.005$ | 100% | 0% | 90 to 106 |
| Limit price, $\delta = 0.002$ | 40% | 12% | 48 to 192 |
| Limit price, $\delta = 0.001$ | 14% | 27% | 44 to 201 |
| Fixed chance, $\varphi = 0.4$ | 40% | 3% | 89 to 105 |
| Fixed chance, $\varphi = 0.1$ | 10% | 16% | 85 to 110 |

The check found one effect and three limits:

- **A threshold in the tolerance.** Between $\delta = 0.005$ and $\delta = 0.002$ the market changes from a
  price that stays near its start to bubbles and crashes, in all 3 runs. The fixed chance leaves the price
  near its start at the same share of unfilled orders, so the price deciding the fill is the cause, and
  the waiting alone is not.
- **Limit 1: no effect with signals drawn equally likely.** With every signal equally likely and
  $\delta = 0.002$, every order filled in the step of placing and the price stayed between 93 and 101.
  The effect needs policies that tend to follow the traders that a trader reads.
- **Limit 2: the price moves in ramps.** Past the threshold, the price rises or falls by about the
  tolerance $\delta$ in step after step (section 3.8). The correlation between the growth rate of the
  price in one step and in the next step was 0.9 to 1.0, against 0.009 for the one-minute SPY data of the
  pilots. A check in which each trader drew its own tolerance kept the threshold and gave 0.88 to 0.99.
- **Limit 3: one market size.** The tolerance at the threshold probably depends on the number of traders,
  because the shares of the dealer grow with the number of traders. The check ran one size.

On the preferential-attachment graph with the conformity $J = 2$, the 1% most-followed traders were
forced to the Sell end for 20 steps. A smaller tolerance gave a smaller fall of the price by the end of
the 20 steps (24% with any price, 9% with $\delta = 0.005$, 2% with $\delta = 0.001$) and a larger share of
the other traders at the Sell end during the 20 steps (35%, 37%, and 42%).

## 8. Left to the builder

- The names of the new fields of the market, and how a step reads one base-3 digit of a rule number
  without computing a power of 3 for every trader.
- The whole-number formula of each bin rounding, as long as the formula agrees with the definition of
  section 3.2 for every sum.
- The order of the changes, as long as the test of unchanged results is written first and passes after
  every change.

## 9. Open items for the author

1. **The base rules of the studies.** The limit price changed the market only with policies that tend to
   follow (section 7, limit 1), so the choice of the base rules, a non-goal of this document, decides
   whether the fill rule matters in a study.
2. **The ramps of the price** (section 7, limit 2), which no check of 2026-12-11 removed.
3. **The tolerance of the studies,** which waits for a check at more than one market size (section 7,
   limit 3).

The author decided the bin rounding of the studies on 2026-12-11: the studies with colors read use
`RoundHalfAwayFromZero()`, so that one followed trader in four at the Buy end reads as bin $1$ and not as
bin $0$ (section 3.4). The pilots of 2026-12-10 keep `RoundHalfTowardZero()` for the nine-bin market. The
shown value of a price-sensitive player (section 3.1) and the names of the new settings (section 4) are
my calls and stay as this document states them unless the author changes them.
