# A market on a social graph: model and studies (design, 2026-12-09)

This document restarts the paper around the market of the CHEME 5800 L16a lecture, a market of
traders on a social graph. It states the model that the new code implements and the studies and
figures of the paper. The code, the documentation site, and the manuscript each get their own
design after this one is approved.

Sources read for this design:

- `weeks/week-16/L16a/` in `CHEME-5800-CourseRepository-Fall-2026`: the lecture notebook and the
  example notebook.
- `code/src/SocialMarket.jl`, `code/src/Types.jl`, and `code/src/Factory.jl` in the same
  repository: the L16a code.

## 1. Intent

The paper studies the social side of crashes and bubbles. Traders decide from what the traders they
follow intend to do, every trader has its own rules, and players enter and leave the market. The
paper asks when a change in who enters the market becomes a crash or a bubble, how much of that
change comes from traders following each other, and what brings the price back.

The author posts the paper on arXiv first and then submits it to npj Complexity by December 31,
2026. PLOS Complex Systems is the backup journal. (Decided 2026-12-09.)

### 1.1 Prior work

A search on 2026-12-09 found no agent-based market on a network in npj Complexity (99 papers) or
in PLOS Complex Systems (about 140 papers). Both journals publish studies of opinions and of
social contagion on networks, and both publish studies of market data. The closest prior work is
in other journals:

| Paper | Model | Finding about the graph |
|---|---|---|
| Granha et al., PNAS 2022 | Two intentions (buy, sell). A trader takes the majority intention of its neighbors, with a chance of dissent. Random graph. | Fat tails and clustered volatility of returns. |
| Zubillaga et al., arXiv 2404.18709 (Physica A 2025) | Three intentions (buy, hold, sell), the same majority rule, on scale-free, small-world, and random graphs with 10,000 traders. | The market depends mainly on the mean number of neighbors, not on the kind of graph. |
| Yu and Rocha, arXiv 2611.27874 (November 2026) | Three intentions. A trader follows or opposes either its neighbors or a market signal. | The spread of the number of neighbors has little effect on market totals. |

In all three models the price is a formula of the net intention, every trader of one type uses
the same rule, and the set of traders is fixed. None has cash, shares, order queues, a dealer, or
traders who leave. I read the full text of Zubillaga et al. in part and the other two papers from
their abstracts, so the manuscript needs a full reading of all three.

The Introduction cites two groups of papers (the author's request, 2026-12-09):

- **Social contagion.** From npj Complexity: Desiderio et al. 2025 (the Reddit collective action
  that led to the GameStop short squeeze), Andres et al. 2025 (telling mechanisms of social
  contagion apart from a local view of the network), and Feng et al. 2026 (artificial agents as
  amplifiers of social contagion). The classic threshold and cascade models of social contagion
  are added when the Introduction is written.
- **The closest prior work.** The three papers of the table, the earlier market models in which
  traders imitate each other, and the earlier markets built from cellular-automaton rules that the
  previous manuscript cited.

Every one of these references is verified through Crossref before it enters the reference list.

### 1.2 What is new

1. **Policies from a very large set of rules, chosen by chance.** A base rule is one of 19,683.
   A policy has one base rule per middle color, so a market with 5 hidden colors has
   $19{,}683^{3}=3^{27}\approx 7.6\times 10^{12}$ possible policies. Each trader draws its own
   policy from a probability distribution with three settings, which can differ between the
   middle colors, and the paper studies the market over those settings. In the prior work of section 1.1, every trader of one type uses the same
   rule.
2. **A trader acts only after its hidden color reaches an end of the ladder,** and then returns
   to color $0$.
3. **A market with budgets.** Traders hold cash and shares, orders wait in queues, and a dealer
   sets the price from its own cash and shares.
4. **An open market.** A trader who runs out of cash or shares leaves, and a new player draws a
   new policy. A change in the distribution from which new players draw produces the crash or the
   bubble.
5. **Size.** The baseline market has 65,536 traders.

### 1.3 The claim about the graph

Two of the papers of section 1.1 report that the kind of graph matters little. The forced-panic
check of section 6 points to an exception. A forced panic among 10 random traders spread to 0.2%
to 0.7% of the other traders on every kind of graph, and a forced panic among the 10
most-followed traders on a preferential-attachment graph spread to 22.5%. The working claim of
the paper has two halves. The kind of graph matters little for the state of a quiet market and
for the statistics of its growth rates. The kind of graph matters a great deal for which traders
can start a crash. Figures 2 and 4 test the first half on the four kinds of graphs, and figure
6 (b) tests the second half (section 7.3). Both halves need runs at 256² before the paper states
them.

## 2. Goals, non-goals, anti-goals

Goals:

- A model in which every trader can have any of the 19,683 base rules, with no hand-picked rule.
- Closed markets and open markets, studied side by side.
- A baseline market of 256 × 256 = 65,536 traders, with a size series up to 512 × 512.
- Network figures. The author does not want grid images.
- New code in the syntax and structure of the L16a code, with full docstrings, comments on each
  step, and a Documenter.jl site on the `gh-pages` branch of the paper repository.
- An arXiv manuscript with an Introduction, Materials and Methods, Results, Discussion,
  Acknowledgements, and Supplemental Information.
- A journal version of the same manuscript in the format of npj Complexity (section 3).

Non-goals:

- Reusing the text, figures, or runs of the current manuscript ("When Selling Spreads").
- Traders that learn their rules or their attention weights. The `learnattention!(...)` function
  of the L16a code stays out of this paper.
- A fundamental value for the stock.

Anti-goals:

- A result that holds for one hand-picked rule, one seed, or one small market.
- A comparison across graphs in which the graphs also differ in the state of the market before
  the event (section 6 lists the cases found in the L16a example).

## 3. Constraints

- Three weeks to the journal deadline. The main text holds seven figures.
- All runs use the author's machine, with at most 10 threads.
- A run uses one thread, and runs are spread across threads, so that a seed always repeats a run.
- Every study uses all four kinds of graphs.
- The Documenter.jl site is required for the submission.
- The 512² market is used only for a few key results.
- If time runs short, the first items to drop are two robustness checks of the Supplemental
  Information: update timing (all traders update in every step, or each trader updates with a
  chance) and the range of the attention weights. After those, the sweeps use fewer values and
  fewer seeds.
- The time of one step must grow in proportion to the number of traders.
- A run cannot store one value per trader per step. At 65,536 traders and 16,000 steps, one such
  matrix is about 8 GB.
- Every reference is verified through Crossref before it enters the reference list.
- The format of npj Complexity. The journal's own pages refused an automated read on 2026-12-09,
  so each item in this list comes from the pages of other npj journals and must be confirmed on
  the "For authors" pages of npj Complexity before the journal version is written.
  - The sections come in the order Introduction, Results, Discussion, Methods. The Results must
    then be readable before the Methods, so the Results open with a short description of the
    model, and every term is defined in the Introduction or the Results.
  - The abstract has about 150 words and no references.
  - The main text holds at most 10 figures and tables. The seven figures of section 7.3 fit.
  - The journal asks for a data availability statement and a code availability statement. The
    release of the code that the paper used gets a citable archive with a DOI.
  - The fee is about 2,790 USD (DOAJ listing).

## 4. Approaches

The open question was what "new traders can have whatever rules they have" means for the studies.

| Approach | What it is | Trade-off |
|---|---|---|
| Two policies | Every trader follows policy A or policy B, and the entry mix is one number. | One clean control setting, but two hand-picked policies. |
| A short menu | Four to six named policies, with a probability for each. | Readable, but the menu is still hand-picked. |
| **Any rule (chosen)** | Each trader draws its base rules from a probability distribution over all 19,683 rules. | Closest to a real market. The studies vary the settings of the distribution, so the distribution needs a small number of settings. |

The author chose the third approach, because it is the closest to reality. The distribution is
then set in three ways, and the paper uses all three:

1. **Sweep** the settings of the distribution and map the market over them.
2. **Calibrate** a reference point, so that growth rates match the statistics of SPY one-minute
   growth rates. The author decided that the calibration is a supplement: the campaigns do not
   wait for it. The main text must still show that the market produces growth-rate trajectories
   and statistics that are at least qualitatively realistic (section 7.3, figure 4).
3. **Select.** A trader who runs out of cash or shares leaves, and a new player draws new rules.
   Uniform entry is the baseline, and a lean of the entry mix toward Buy or Sell rules produces
   the bubble or the crash.

## 5. The model

### 5.1 Kept from L16a

- **Graph.** A directed social graph of four kinds: grid, random, preferential attachment, and
  small world. Trader $i$ follows the traders in its follow set, and looks at each of them in a
  step with the chance of an attention weight.
- **Hidden color and intention.** Each social trader has a hidden color from $-K$ to $K$. A
  trader at color $K$ shows Buy, a trader at color $-K$ shows Sell, and every other trader shows
  Hold. A trader at either end returns to color $0$ in the next step.
- **Bin, base rule, policy.** The bin $b\in\{-4,\dots,4\}$ is the rescaled, rounded sum of the
  intentions that a trader reads. A base rule gives a signal (Buy, Hold, or Sell) for each bin
  and is written as a rule number in base 3. A policy gives each middle color its own base rule.
  A Buy signal moves a trader one color up, and a Sell signal one color down.
- **News.** With the chance $\nu$, a trader's color moves one more step, up or down.
- **Price-sensitive traders.** A price-sensitive trader follows no one. It buys when the price is
  below a band around its own moving average and sells when the price is above the band.
- **Orders and the dealer.** Each order is for one share. Orders wait in a buy queue and a sell
  queue, and an order is canceled after $\tau$ steps. Orders at the fronts of the two queues
  trade with each other, and the dealer fills orders that are left over. The dealer keeps the
  product of its cash and its shares fixed, and its price is its cash divided by its shares.

### 5.2 Changed for the paper

1. **Every trader has its own policy.** A trader draws one base rule for each middle color. The
   nine signals of a base rule are drawn one at a time. For bin $b$, the chance of the signal
   $a\in\{-1,0,1\}$ is proportional to $\exp\left(h\,a+J\,(b/4)\,a-\mu\,|a|\right)$.
   - The lean $h$ favors Buy signals when positive and Sell signals when negative.
   - The conformity $J$ favors agreeing with the traders that a trader follows when positive, and
     opposing them when negative.
   - The Hold preference $\mu$ favors Hold signals when positive.
   - With $h=J=\mu=0$, every one of the 19,683 rules is equally likely.
   - Each middle color $s$ can have its own settings $(h_{s},J_{s},\mu_{s})$ (the author's
     decision, 2026-12-09). A lean $h_{s}$ that grows with the color $s$, for example, makes a
     trader who has started toward Buy more likely to reach the Buy end. The studies of section
     7.3 give every middle color the same settings. One check in the Supplemental Information
     uses a lean that depends on the color. (My call.)
2. **Entry mix.** The entry mix is the set of values $(h,J,\mu)$, one set for all middle colors
   or one set for each, from which a new player draws its
   policy, together with the chance $q$ that the new player is price-sensitive. The entry mix can
   change at a chosen step, for good or for a chosen number of steps.
3. **Leaving and entering.** In an open market, a trader leaves when it has no shares, or when its
   cash is below the dealer's price. The check runs after each step, and a player is not removed
   in the step in which it enters.
   - The leaver keeps its cash and its shares, which leave the market with it.
   - The leaver's orders in the two queues are canceled.
   - A new player takes the seat with the starting cash and the starting shares, a policy drawn
     from the entry mix, color $0$, and a Hold intention.
   - The new player keeps the seat's follow set, followers, and attention weights. A
     price-sensitive new player does not use the follow set.
   - Price-sensitive traders leave by the same rule.
   - A closed market has no leaving and no entering.
   - The random turnover of L16a (a new player takes a seat with a fixed chance per step) stays
     available as a comparison.
4. **Settings per trader.** The dealer's fill limit, the number of price-sensitive traders, and
   the size of a panic group are each set as a fraction of the number of traders.
5. **Symmetric rounding of the bin.** L16a rounds halves toward Sell. A half occurs only when the
   number of traders that a trader follows is a multiple of 8, so the rounding matters only on a
   graph in which some traders follow a multiple of 8 traders, and its effect differs between
   graphs. The paper rounds halves toward bin $0$. The L16a rounding stays available for a check in
   the Supplemental Information.
6. **Separate random streams.** The graph, attention, news, the price-sensitive traders, the
   order of new orders, entry, and random turnover each draw from their own stream. The policies
   of the starting players come from the entry stream, because the starting players are seated the
   same way as every later player. Before each entry, the entry stream is reseeded from an entry
   seed, the seat, and the step, so the draws of a new player depend only on the entry seed, the
   seat, and the step, and each entry uses the same number of random numbers. A run and its control
   then use the same random numbers wherever the two runs agree. With the same entry seed, a seat
   that changes players at the same step in both runs gets a new player who takes the same draws,
   whatever the entry mix of each run and whatever happened at the other seats. When the two runs
   also have the same entry mix, the new player is the same in both runs: it has the same policy,
   and it is price-sensitive in both runs or in neither.
7. **Records.** A run records one row of market totals per step, snapshots of every trader at
   chosen steps, and one row for each trader who leaves (section 7.2).
8. **The forced panic of L16a** stays available. A panic group has the same number of traders on
   every graph, so the panic group itself places the same number of Sell orders. The groups differ
   in their total number of followers: a group is a run of consecutive traders in the ranking by
   followers, from the most-followed traders down to average traders. The study reports the total
   followers of each group. On the grid every trader has 4 followers, so every group has the same
   total. (My call.)
The only way a player is replaced in an open market is item 3: a trader who runs out of shares or
of cash leaves, and a new player takes the seat. No study replaces a trader who can still trade.

### 5.3 Sizes

The baseline market has 256 × 256 traders. The size series is 64², 128², 256², and 512² traders.
Square numbers keep the grid available at every size.

## 6. What the throwaway checks found

I ran five checks with the L16a code and one check with a simplified copy of its social step. The scripts are in
the session scratchpad and are not paper code. Every number in this section comes from small
markets and few seeds, and each must be confirmed at 256² before the paper states it.

| Check | Setting | Result |
|---|---|---|
| L16a panic, 20 seeds, 225 traders | The 10 most-followed traders panic on preferential attachment. | 22.5% of the other social traders show Sell per panic step, against 0.1% in the control. |
| Same | The 10 most-followed traders have 447 followers on preferential attachment and 40 on the grid. | With 10 random traders (34 to 40 followers on every graph), 0.2% to 0.7% show Sell on every graph. |
| Same | Rule 6426 before the panic. | Price 100 to about 490 in 500 steps on the grid. 9% of traders can afford a share on the grid, 65% on preferential attachment. |
| Same | Rule 19305, closed, 10,000 steps. | Price stays near 100. About 0.13% of traders buy and 0.13% sell per step. |
| Drawn rules, closed, 4 seeds | Uniform draw. | About 5% buy and 5% sell per step. Price near 100. |
| Same | Lean $h=-0.5$, $0$, $0.5$ with $J=2$, preferential attachment. | Final price 22, 111, 334. |
| Same | Conformity $J$ from 0 to 6. | Step-to-step correlation of net intentions from −0.30 to 0.47 (preferential attachment). |
| Leaving when empty, uniform entry, 3 seeds, 20,000 steps | Compared with random turnover. | About 1,400 traders leave. Buy share 0.29% against 5.3% to 5.6%. Median age of traders in the market about 4,400 to 4,900 steps against 700. |
| Same | A rule that removes a trader who lost half of its starting wealth. | No trader leaves. |
| Entry lean from step 10,000, leaving when empty | Sell lean $h=-0.5$; Buy lean $h=0.5$. | Price 96 to 22 by step 20,000; price 96 to 449 at step 15,000 and 333 at step 20,000. 491 and 1,690 traders leave. |
| Same, conformity $J=0$ against $J=2$ | Random turnover. | Crash to 8 against 2. Bubble to 505 against 850. |
| Same | Leaving when empty. | Crash to 22 against 21. Bubble to 333 against 321. |
| Entry lean for 2,000 steps, then uniform entry | 0, 20, or 60 price-sensitive traders of 225. | After 18,000 more steps the price is back between 84 and 107, from a peak of 239 or a low of 44 with no price-sensitive traders. With 60, the bubble peaks at 128. |
| Same | A leaver's shares are sold to the dealer. | The price falls to 10 to 18 before any lean. |
| Size, 225 to 3,600 traders | The same temporary lean. | The crash, the bubble, and the return keep their shape. Price volatility per step falls from 0.0025 to 0.0008, and to 0.0015 when the fill limit grows with the market. |
| 65,536 traders, hidden colors only | The 1% most-followed traders panic. | 62% of traders below color 0 at the end of the panic, against 17% before. |

Problems in the L16a example that the new design removes:

- Rule 6426 builds a bubble before the panic, and each graph then enters the panic in a different
  state. Drawn rules with $h=0$ have no drift.
- The 10 most-followed traders have very different numbers of followers on different graphs. The
  panic group is now matched by total followers.
- The quiet run and the panic run stop sharing random numbers once the panic starts. Separate
  random streams fix this.

## 7. Studies and figures

### 7.1 Measurements

- **Buy share, Sell share:** the share of social traders at the Buy end, or at the Sell end, in a
  step. The two shares count the players who held the seats during the step, before any player
  leaves. In an open market, a player who sells its last share leaves at the end of that same
  step, and that player still counts in the Sell share of the step.
- **Net intention:** the Buy share minus the Sell share.
- **Growth rate:** the change in the logarithm of the price over one step.
- **Volatility:** the standard deviation of the growth rate.
- **Mean signal, signal slope, and Hold share of a policy:** the mean signal of a base rule is the
  mean of its nine signals, the signal slope of a base rule is the least-squares slope of its nine
  signals against the bin $b$, and the Hold share of a base rule is the share of its nine signals
  that are Hold. Each trait of a policy is the mean of that trait over the policy's base rules. The
  **resting signal** is the signal at bin $0$.
- **Excursion:** the largest distance of the price from its level before an event.
- **Half-return time:** the number of steps after an event ends until the price has covered half
  of the distance back.
- **Age:** the number of steps since a trader entered.

### 7.2 Records of a run

- One row per step. The Buy share, the Sell share, and the number of traders at each color are
  counted before any player leaves. The shares of traders who can buy and who can sell and the
  means of the mean signal, the signal slope, and the Hold share are taken at the end of the step,
  after new players are seated. The row holds: price, Buy share, Sell share, number of traders at
  each color, new orders, orders traded between traders, orders filled by the dealer, canceled and
  rejected orders, queue lengths, traders who left, share of traders who can buy and who can sell,
  and the means of the mean signal, the signal slope, and the Hold share of the policies in the
  market.
- Snapshots at chosen steps: every trader's color, cash, shares, age, and policy.
- One row per leaver: step, seat, age, and the mean signal, signal slope, Hold share, and resting
  signal of its policy.
- The graph: the follow set of every trader.

These records are enough to draw any of the four network pictures of section 7.4.

### 7.3 The seven figures

| Fig. | Study | Design | Figure |
|---|---|---|---|
| 1 | **The model.** | No runs. | Schematic: graph, ladder, a rule drawn from the entry mix, queues and dealer, leaving and entering. |
| 2 | **Closed market with drawn rules.** How do the lean $h$ and the conformity $J$ of the entry mix set the state of a market that no one enters or leaves? | Sweep $h$ and $J$ on four graphs at 256², about 5 seeds. | Maps of Buy share, Sell share, final price, and step-to-step correlation of net intentions. |
| 3 | **Open market with uniform entry.** Which traders survive? | Uniform entry with leaving when empty, against random turnover and against the closed market. Social and price-sensitive new players. | Policies of the traders who stay against the policies of new players; age at leaving; trading and budgets, closed beside open. |
| 4 | **Growth rates beside SPY.** Does the baseline market of figure 3 produce realistic growth rates? | Long runs of the baseline market at 256² on each of the four kinds of graphs, beside SPY one-minute growth rates within each trading day. | A growth-rate trajectory of the market beside one of SPY; the distributions of growth rates; the correlation of growth rates, and of their absolute values, against the lag. |
| 5 | **The entry mix leans toward Sell or Buy.** | Shift $h$ of the entry mix at one step, for several values of $h$ of both signs. | Price, mean signal of the policies in the market, and leavers over time; the rise and fall of the bubble. |
| 6 | **The social side.** How much of a crash or a bubble comes from traders following each other? | (a) The same shift of the entry mix with $J=0$ and $J>0$, on four graphs. (b) A forced panic (section 5.2, item 8) among the most-followed traders or among average traders, with $J=0$ and $J>0$. (c) Volatility against market size for $J=0$ and $J>0$. | Depth and speed of the crash, height of the bubble; volatility against the number of traders. |
| 7 | **What brings the price back.** | A forced panic (section 5.2, item 8), in a closed market and in an open market. A temporary lean of the entry mix, which exists only in an open market. Varied: the share of price-sensitive traders, $J$, the cash per share that a new player brings. | Excursion, half-return time, and overshoot; closed beside open. |

Figure 2 may show four similar maps, one per kind of graph. That result agrees with the prior
work of section 1.1 in a market with budgets and a dealer, and it supports the first half of the
claim of section 1.3. Figure 4 shows the growth rates on each of the four kinds of graphs, for
the same half of the claim. Figure 4 is also required for a second reason: the papers of section
1.1 show fat tails, clustered volatility, and uncorrelated returns beside real indices. Figure
6 (b) is the result that the prior work lacks.

Supplemental Information, one figure or table each: the reference settings matched to SPY
one-minute growth rates (volatility, weight of the tails, and how long volatility persists; free
settings $\mu$, $J$, the dealer's depth, and $\nu$); dealer depth, fill limit, and patience; the size series; update timing; ladder
length $K$; attention weights; bin rounding; a lean that depends on the color; the exit rules; a forced panic on the L16a settings
for comparison with the lecture.

### 7.4 Network figures (open)

The author wants network figures and has not chosen a style. Four mockups exist in
`.superpowers/brainstorm/98727-1796831617/content/`: a small companion market, a sampled
neighborhood of the large market, the whole market with the most-followed traders in the middle,
and a network of groups. The choice waits until real runs exist. The records of section 7.2 serve
all four.

### 7.5 Pilots before the campaigns

Four pilots at 256² decide whether figures 4, 6, and 7 can carry their claims:

1. **The social effect when traders leave when empty.** The check found no effect of $J$ once
   traders leave when empty, and a large effect under random turnover. The pilot finds out why. My
   guess is that trading is too thin after selection for a trader to read any intention. The pilot
   varies the Hold preference $\mu$ of new players, the news chance $\nu$, and the starting cash
   and shares.
2. **The level that the price returns to.** New players bring 1,000 USD and 10 shares, which is
   100 USD per share, and the price returns to about 100. The pilot changes the cash that a new
   player brings and checks whether the level moves with it.
3. **Volatility against market size.** With $J=0$, volatility should fall as the market grows.
   The pilot checks whether volatility stops falling when $J>0$.

4. **Growth rates of the baseline market.** The pilot compares the tails of the growth rates, the
   correlation of growth rates, and the correlation of their absolute values with SPY. An earlier
   test of a ladder market (November 19, 2026, 32 × 32 traders, Rule 19280) found fat tails and
   persistent volatility, with 27% of steps showing no price change. If the baseline market is
   not qualitatively realistic at 256², the pilot looks for the nearest settings that are.

If the first pilot finds no social effect under any setting, figure 6 is rebuilt around random
turnover and the forced panic, and the author decides the title claim again.

## 8. Order of work

1. This design.
2. The design and plan of the new code. The first tasks after the core are a test that a run
   repeats from its seed and a test that the time per step grows in proportion to the number of
   traders.
3. The four pilots of section 7.5.
4. The campaigns for figures 2 to 7 and the Supplemental Information.
5. The figures, with the network style chosen from real runs.
6. The Documenter.jl site on `gh-pages`, which the submission requires, and the archive of the
   code release with a DOI.
7. The arXiv manuscript.
8. The journal version in the format of npj Complexity.

## 9. Left to the builder

- The values of each sweep, the number of seeds, and the run lengths, within the run budget.
- The data layout of the records.
- The algorithm that builds each graph, as long as its time grows in proportion to the number of
  links.

## 10. Open items for the author

- Decided 2026-12-09: the current manuscript, its code, and its outputs are kept at the tag
  `grid-market-v1` and removed from `main`. The new package is named `SocialGraphMarkets`.
- Decided 2026-12-09: the journal is npj Complexity, with PLOS Complex Systems as the backup.
  Neither journal had a Journal Impact Factor that a search could find on that date.
- Whether the paper takes the statistical-physics route as well (a mean-field theory, a version
  of the model in which a trader redraws its signals in every step, and a finite-size analysis).
  The pilots show whether figure 2 has a sharp boundary that sharpens with market size. Without
  one, this route is closed.
- Whether the paper repository can include the SPY one-minute data
  (`lectures/week-13/L13b/advanced/one_minute/data/SPY-OHLCV-1-min-2025-2026.jld2` in
  `CHEME-5660-CourseRepository-Fall-2026`), or only statistics computed from it.
- The title.
