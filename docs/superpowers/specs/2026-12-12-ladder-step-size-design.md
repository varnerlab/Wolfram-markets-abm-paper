# The largest step on the ladder as a setting (design, 2026-12-12)

This document adds one setting to the market of
`docs/superpowers/specs/2026-12-11-general-ladder-and-bins-design.md`, which this document calls the
2026-12-11 design. Every definition of the 2026-12-11 design stays in force unless a section of this
document replaces it. The symbols are those of the 2026-12-11 design: the colors run from $-K$ to $K$,
the bins run from $-B$ to $B$, and a base rule gives one signal $a_b$ for each bin $b$.

## 1. Intent

In the package now, a signal $a_b$ is Sell ($-1$), Hold ($0$), or Buy ($1$), and a social trader at a
middle color moves one color in a step at most. A base rule therefore has two answers to a weak Buy
neighborhood: the base rule ignores the weak neighborhood (signal $0$), or it moves the trader exactly
as far as the strongest Buy neighborhood does (signal $1$). The bins tell a trader how strong its
neighborhood is, and the trader cannot answer in proportion. The author asked for a market in which a
base rule can move a trader further when the neighborhood is stronger, so that the studies can ask
whether selling spreads faster as it gets stronger.

The goal is one new setting, the largest step $D$, a whole number at least $1$. A signal becomes a
whole number of colors from $-D$ to $D$. With $D = 1$ the market is the market of the package now, and
every run with $D = 1$ equals the run of the package now, number for number.

This change does not touch the reading, the sum, the bin, the rounding, the fill rules, the orders that
wait, the price-sensitive players, the dealer, the exit rules, the news, or the panic group. This
change adds no study script; the studies that compare $D = 1$ with $D = 2$ are a later piece of work.

## 2. Approaches

Three ways to let a trader answer a strong neighborhood more strongly were considered.

1. **A largest step $D$, with signals from $-D$ to $D$ (chosen).** Each signal of a base rule is a
   whole number of colors, so the base rule itself says how far to move at each bin. The number of base
   rules grows from $3^{2B+1}$ to $(2D+1)^{2B+1}$. This approach keeps the rule table and the rule
   number of a Wolfram-type model, and $D = 1$ is the package now.
2. **Signals stay $-1$, $0$, $1$, and a fixed formula multiplies the step by the size of the bin.**
   The number of base rules stays $3^{2B+1}$. The strength of the answer is then the same formula for
   every trader, and no base rule can differ from another in how strongly it answers, so the approach
   removes the property that the author asked about.
3. **Each signal names the next color, as in a classical totalistic rule.** A trader could reach any
   color from any color in one step, and the number of base rules becomes $(2K+1)^{2B+1}$. The ladder
   length $K$ would then no longer set how many signals a trader needs before it trades, which is the
   property of the ladder that the 2026-12-11 design studies.

The author chose approach 1 in the conversation of 2026-12-12.

## 3. Definitions

### 3.1 The signal and the step

The setting `maxstep` gives the largest step $D$. A signal $a_b$ of a base rule is a whole number from
$-D$ to $D$: a positive signal is a Buy signal, a negative signal is a Sell signal, the signal $0$ is
the Hold signal, and the size $|a_b|$ is the number of colors that the trader moves. In a step, a social
trader at a middle color $s$ whose order does not wait moves to the color

$$s' = \max\!\big(-K,\ \min\!\big(K,\ s + a^{(s)}_{b}\big)\big),$$

where $a^{(s)}_{b}$ is the signal at the trader's bin $b$ of its base rule for color $s$. A step that
would pass an end of the ladder stops at that end. With $K = 2$ and $D = 2$, a trader at color $0$ with
the signal $2$ moves to color $2$, the Buy end, and intends to buy in that step, and a trader at color
$1$ with the signal $2$ also stops at color $2$. The news still moves a color by one, after the step of
the base rule, and a trader at an end of the ladder still returns to color $0$ or waits with its order,
as the 2026-12-11 design says.

The largest step $D$ is at most $2K - 1$, the distance from the lowest middle color $-K + 1$ to the Buy
end $K$. A larger step could never be taken in full, so the market builder rejects it. With $K = 1$,
three colors, the only largest step is $D = 1$.

### 3.2 The rule number

The rule number reads the $2B + 1$ signals of a base rule as the digits of a number in base $2D + 1$,
with the signal at bin $-B$ as the lowest digit:

$$R = \sum_{b=-B}^{B} (a_b + D)\,(2D+1)^{\,b+B}.$$

The rule numbers run from $0$, the base rule that signals $-D$ at every bin, to $(2D+1)^{2B+1} - 1$, the
base rule that signals $D$ at every bin. With $D = 1$ the rule number $R$ is the rule number of the
package now. With five bins there are $243$ base rules for $D = 1$ and $3{,}125$ for $D = 2$, and with
nine bins there are $19{,}683$ for $D = 1$ and $1{,}953{,}125$ for $D = 2$. A rule number means a
different base rule at a different largest step $D$, so a rule number is always stated together with the
number of bins and the largest step $D$. Every rule number must fit in a 64-bit whole number, so the
number of bins $2B + 1$ is at most the largest odd number with $(2D+1)^{2B+1} \le 2^{63} - 1$: $39$ bins
for $D = 1$, $27$ for $D = 2$, $21$ for $D = 3$, and $19$ for $D = 4$.

### 3.3 The entry mix

The entry mix draws the signals of a base rule one bin at a time, with one random number for each bin, as
in the package now. For middle color $s$ and bin $b$, the chance of the signal $a$ from $-D$ to $D$ is
proportional to

$$\exp\!\Big(h_s\,\frac{a}{D} + J_s\,\frac{b}{B}\,\frac{a}{D} - \mu_s\,\frac{|a|}{D}\Big),$$

where $h_s$ is the lean, $J_s$ is the conformity, and $\mu_s$ is the Hold preference of middle color
$s$. The lean $h_s$ and the conformity $J_s$ multiply the factor $a/D$, which runs from $-1$ to $1$ for
every largest step $D$, as the factor $b/B$ runs from $-1$ to $1$ for every number of bins. The Hold
preference $\mu_s$ multiplies the factor $|a|/D$, which runs from $0$ to $1$. The three settings
therefore act with the same strength on the largest signals $-D$ and $D$ for every largest step $D$.
With $D = 1$ the chances are the chances of the package now. With $h_s = J_s = \mu_s = 0$, each of the
$2D + 1$ signals has the chance $1/(2D+1)$ at every bin. As an example, with $D = 2$, $h_s = \mu_s = 0$,
and $J_s = 2$, the chances of the signals $-2, -1, 0, 1, 2$ at the bin $b = B$ are $0.012$, $0.032$,
$0.086$, $0.234$, and $0.636$. The random number of a bin chooses the signal by the running sum of the
chances from the signal $-D$ upward, which for $D = 1$ is the comparison of the package now, so a new
player with $D = 1$ draws the base rules that it draws now. The entry of a new player still uses
$1 + (2B+1)(2K-1) + 2$ random numbers.

### 3.4 Traits

The four traits of a base rule keep their formulas, with the signals now from $-D$ to $D$. The mean
signal is the mean of the $2B + 1$ signals, in colors for each step, and runs from $-D$ to $D$. The
signal slope is the least-squares slope of the signals against the bin. The Hold share is the share of
the $2B + 1$ signals that are $0$, and the resting signal is the signal $a_0$ at bin $0$. The traits are
not divided by the largest step $D$, so a run with $D = 1$ records the trait means that it records now.

## 4. Settings and names

| Quantity | Symbol | Package setting | Study setting | Values |
|---|---|---|---|---|
| The largest step | $D$ | `maxstep` | `maxstep` | a whole number from $1$ to $2K - 1$ |

The policy builder, the entry-mix builder, and the market builder each require `maxstep`, as they
require `bins`, and the market stores it as `market.maxstep`. The rule functions take the largest step
as their last argument: `rulesignals(rule, bins, maxstep)`, `rulenumber(signals, maxstep)`,
`rulesignal(rule, b, bins, maxstep)`, and `ruletraits(rule, bins, maxstep)`. No function has a default
largest step, so that no call hides the assumption $D = 1$. The function `baselinesettings()` of the
studies gains the entry `maxstep = 1`, and the function `loadcase(...)` fills in `maxstep = 1` for a
case saved before this change. The function `setentrymix!(market, mix)` requires an entry mix with the
largest step of the market.

## 5. Tests

1. Every reference run under `test/reference/` equals its saved files with `maxstep = 1`.
2. The functions `rulesignals(...)` and `rulenumber(...)` are inverses for $D = 2$ and $D = 3$, at the
   smallest and the largest number of bins of each, and the rule numbers $0$ and $(2D+1)^{2B+1} - 1$
   give the signals $-D$ and $D$ at every bin.
3. The builders reject a largest step below $1$ or above $2K - 1$, a number of bins above the limit of
   section 3.2 for the largest step, and a rule number outside $0$ to $(2D+1)^{2B+1} - 1$.
4. By hand, with $K = 2$ and $D = 2$: a trader at color $0$ with the signal $2$ reaches color $2$ and
   places a Buy order in that step, a trader at color $1$ with the signal $2$ stops at color $2$, and a
   trader at color $-1$ with the signal $-2$ stops at color $-2$.
5. The chances of the entry mix equal the example of section 3.3 to three decimals, the chances with
   $D = 1$ equal the chances of the package now bit for bit, and with $h_s = J_s = \mu_s = 0$ and
   $D = 2$ the five signals are drawn in equal shares.
6. The traits of a base rule with $D = 2$ equal hand values, and the trait means of a run with $D = 2$
   equal the sums over the rule numbers of the players in the seats.
7. A run with $D = 2$ under each fill rule keeps the four rules of an order that waits.
8. A study case saved before this change loads with `maxstep = 1`.

## 6. Left to the builder

The builder chooses how a step reads one digit of a rule number in base $2D + 1$ without allocating, and
whether the powers of $2D + 1$ are stored. A step with $D = 1$ must take at most $1.1$ times as long as
a step of the package now. The builder restates every page of the site and every docstring that says a
trader moves one color, that a signal is $-1$, $0$, or $1$, or that there are $3^{2B+1}$ base rules, for
a general largest step $D$.

## 7. Calls made in this document, for the author to check

1. The entry mix divides the signal by the largest step $D$ (section 3.3). The other choice is the
   formula of the package now with the signal $a$ undivided, under which the same lean, conformity, and
   Hold preference act more strongly as the largest step $D$ grows.
2. The traits are not divided by the largest step $D$ (section 3.4).
3. The news still moves a color by one (section 3.1).
4. The largest step $D$ is at most $2K - 1$ (section 3.1).
5. The setting is named `maxstep`, and every builder and rule function requires it (section 4).
6. A trader at an end of the ladder still returns to color $0$, as in the package now. The author has not
   yet said whether a trader at an end should read its neighbors again, as in a classical Wolfram rule;
   that question is separate from the largest step $D$ and this document leaves it as it is.
