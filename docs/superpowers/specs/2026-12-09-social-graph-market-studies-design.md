# A market on a social graph: model and studies (design, 2026-12-09)

This document restarts the paper around the market of the CHEME 5800 L16a lecture, a market of
traders on a social graph. It states the model that the new code implements and the studies and
figures of the paper. The code, the documentation site, and the manuscript each get their own
design after this one is approved.

**Figure plan updated 2026-12-13.** The studies in section 7.3 use limit orders. The only information
a social trader reads from the traders it follows is their visible colors. Sections 1 to 6 describe
the earlier design and pilots. The fill rules implemented in the package are in the
[ladder and limit-order design](2026-12-11-general-ladder-and-bins-design.md).

**Revision of 2026-12-11.** After the pilots of section 6.1, the author restated what the paper tests,
and the design changed. Section 1 states the intent in the author's words and drops the second question
of the first design. Sections 4.1 and 5.2, item 9 add episodes, in which a social trader stays at one
end of the ladder for several steps. Section 6.2 gives the checks behind the two changes. Section 7.3
holds the new plan of the figures, and section 7.3.1 keeps the first plan, because sections 6.1 and 7.5
use its figure numbers. Section 7.6 lists the pilots of the new plan, and section 10 lists the open
items. At the time of that revision, the author had chosen hidden colors, two variants of an episode,
and an order in each step of an episode. The rest of that revision was a proposal.

Sources read for this design:

- `weeks/week-16/L16a/` in `CHEME-5800-CourseRepository-Fall-2026`: the lecture notebook and the
  example notebook.
- `code/src/SocialMarket.jl`, `code/src/Types.jl`, and `code/src/Factory.jl` in the same
  repository: the L16a code.

## 1. Intent

The paper links crashes and bubbles to the decision rules of investors (the author's statement,
2026-12-11). The previous paper, kept at the tag `grid-market-v1`, made that link in a market on a
grid. Every trader of the grid market used one of two rules that differ in one entry, and a crash
appeared once the share of traders who used the second rule passed a threshold. The grid market had
four limits, and this paper removes each of them:

- **No social network.** A trader of the grid market read its four neighbors on the grid. A trader now
  reads the traders that it follows on a directed social graph.
- **No leaning.** A trader of the grid market showed a new intention in every step. A trader now leans
  toward Buy or toward Sell on a ladder of hidden colors and acts only when its color reaches an end of
  the ladder.
- **Two rules.** The two rules of the grid market were picked by hand. Every trader now draws its own
  policy, with one base rule for each middle color of the ladder, from all 19,683 base rules.
- **A closed market.** In a closed market with budgets, the traders who reach an end of the ladder
  again and again run out of cash or of shares, and their intentions stop becoming orders (section
  6.2). Players now leave and enter, as investors with different views leave and enter a real market.

The paper asks three questions:

1. **Entry.** How do the policies of the players who enter set the price? When does a change in who
   enters become a crash or a bubble, and what level does the price return to after the change ends?
2. **Who stays.** Which traders stay in an open market, and what do the traders who stay read from the
   traders that they follow?
3. **Episodes.** When some traders stay at one end of the ladder for several steps, how far does their
   selling or buying spread to the other traders? How does the spread depend on the number of traders
   who follow them, and on how the policies of those followers respond?

The first design, of 2026-12-09, asked as its second question how much of a crash or a bubble comes
from traders following each other. The first design measured the answer by comparing markets whose
policies were drawn with the conformity $J=0$ and with $J>0$ (section 5.2, item 1). That question and
the conformity $J$ came from the design, not from the author and not from L16a, and the author dropped
the question on 2026-12-11. The conformity $J$ stays in the model as one setting of the draw of the
policies: the conformity $J$ sets how often the signals of a drawn base rule agree with the traders
that a trader follows. Question 3 uses the conformity $J$ in that role.

The author posts the paper on arXiv first and then submits it to npj Complexity by December 31,
2026. PLOS Complex Systems is the backup journal. (Decided 2026-12-09.)

### 1.1 Prior work

A search on 2026-12-09 found no agent-based market on a network in npj Complexity (99 papers) or
in PLOS Complex Systems (about 140 papers). Both journals publish studies of opinions and of
social contagion on networks, and both publish studies of market data. The closest prior work is
in other journals:

| Paper | Model | Finding about the graph |
|---|---|---|
| Granha et al., PNAS 2022 | Two intentions (buy, sell). A trader takes the majority intention of its neighbors, with a chance of dissent. Random graph. | Fat tails and clustered volatility in price growth rates. |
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

The revision of 2026-12-11 adds two groups that need a search before the Introduction is written. The
first group holds the market models with noise traders, the field's term for traders whose orders do
not come from information about the stock. A trader in an episode (section 5.2, item 9) resembles a
noise trader. The second group holds the models in which a market changes its state once the share of
one type of trader passes a threshold, which is the result of the previous paper. I said on 2026-12-11
that a threshold in the share of one type of agent is a known result of the threshold and cascade
models of social contagion and of the market models with mixed types of traders. That statement and
the definition of a noise trader came from memory. No search was run, and no source of either has been
read.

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
most-followed traders on a preferential-attachment graph spread to 22.5%. The forced-episode check of
section 6.2 points the same way in the new code, at 16,384 traders on a preferential-attachment graph
with leaving when empty. In the run without the episode, between 0.3% and 0.4% of the traders show Sell
in a step. A forced Sell episode of 10 steps among the 1% most-followed traders raised the share of the
other traders who show Sell in a step to 3.8% and 3.9% in the two runs at the conformity $J=0$, to 14%
at $J=2$, and to 21% at $J=4$. At $J=0$ the share of the traders who show Buy rose as far, to 3.8%, so
the episode made the other traders trade in both directions, and at $J=2$ and 4 the episode made the
other traders sell. The same episode among a random 1% of the traders raised the share of the other
traders who show Sell to between 0.4% and 0.9%. The working claim of the paper has two halves. The kind
of graph matters little for the state of a quiet market and for the statistics of its growth rates. The
kind of graph matters a great deal for which traders can start a crash. Figures 2 and 6 test the first
half on the four kinds of graphs, and figure 5 tests the second half (section 7.3). Both halves need
runs at 256² before the paper states them.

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

- Three weeks to the journal deadline. The main text holds at most seven figures.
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
  - The main text holds at most 10 figures and tables. The figures of section 7.3 fit.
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
   and statistics that are at least qualitatively realistic (section 7.3, figure 6).
3. **Select.** A trader who runs out of cash or shares leaves, and a new player draws new rules.
   Uniform entry is the baseline, and a lean of the entry mix toward Buy or Sell rules produces
   the bubble or the crash.

### 4.1 Approaches to the quiet market (2026-12-11)

When traders leave when empty, between 96% and 98% of the social traders read bin $0$ in a step
(section 6.1), because few of the traders that they follow are at an end of the ladder. A social trader
then uses one of the nine signals of each of its base rules in almost every step, and the social graph
carries almost nothing from one trader to another. The open question was how the traders who stay get
something to read.

| Approach | What it is | Trade-off |
|---|---|---|
| Followers read the color | A trader reads the hidden colors of the traders that it follows, in place of the Buy and Sell intentions at the two ends. | A trader reads something in every step, but the color is no longer hidden. The author rejected this approach: the color stays hidden. |
| More news | A higher news chance $\nu$. | No change to the model. News moves one trader by one color in one step, so no trader shows one intention for several steps. In pilot 1, $\nu=0.2$ raised the share of social traders who read a bin other than $0$ only to between 0.096 and 0.145. |
| Random turnover | A new player takes a seat with a fixed chance per step, in place of leaving when empty. | No change to the model, and 26% to 38% of the social traders read a bin other than $0$ in pilot 1. Between 81% and 87% of the traders at an end cannot back their intention, so most of what a trader reads never becomes an order. |
| **Episodes (chosen)** | A social trader jumps to an end of the ladder and stays there for a number of steps drawn from a Poisson distribution, as a jump episode of the author's JumpHMM model. | The followers of the trader read one intention for several steps, and the color stays hidden. The model gains three settings and two variants. |

The author chose episodes on 2026-12-11. Section 5.2, item 9 defines an episode.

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
9. **Episodes in the December 11 design.** The preliminary checks used the rules in this item.
   Section 7.3 gives the order and visible-color rules for episodes in the planned figures.
   - **Start and length.** In each step, a social trader who is not in an episode starts an episode
     with the chance $\epsilon$. The trader then draws the length $L$ of the episode, in steps, from a
     Poisson distribution with the mean $\lambda$, and a draw of $L=0$ starts no episode. The author's
     JumpHMM model starts a jump episode and draws its length the same way.
   - **The end of the ladder.** A trader in an episode is at the Sell end with the chance $p_{S}$ and
     at the Buy end otherwise. The model has two variants, and the author asked for both. In the first
     variant the trader draws the end once, when the episode starts, and keeps that end for the $L$
     steps. In the second variant the trader draws the end again in each of the $L$ steps, as the
     JumpHMM model draws the sign of each jump of an episode. Episodes start with the same chance
     $\epsilon$ and have the same lengths in both variants, and only in the first variant does a trader
     show one intention for several steps. The second variant is the control for the first.
   - **A step of an episode.** The trader's color is the color of the end, the trader shows the
     intention of that end to its followers, and the trader places an order for one share on that side
     (the author's decision: a trader in an episode places an order in each step). An order that the
     trader cannot back is rejected, as for every other trader.
   - **After the episode.** In the step after the last step of the episode, the trader returns to
     color $0$, as every trader at an end does, and its policy and the news act again.
   - **Leaving.** An episode ends when its trader leaves, and the new player starts without an episode.
     With leaving when empty, a trader in a Sell episode leaves at the end of the step in which the
     trader sells its last share, so a Sell episode cannot outlast the shares of its trader, and a
     trader in a Buy episode leaves once its cash is below the price.
   - **Which traders.** Any social trader can have an episode, so an episode is a state of a trader
     and not a kind of trader. Price-sensitive traders have no episodes. (My call. The other choice is
     a fixed set of traders who alone have episodes. The forced episode of this item covers a chosen
     set of traders.)
   - **Forced episodes.** A study can start an episode by hand: a chosen group of traders is at a
     chosen end of the ladder for chosen steps. The forced panic of item 8 is a forced Sell episode,
     and the forced episode adds the Buy end.
   - **Random stream.** Episodes draw from their own random stream (item 6), so a market with
     $\epsilon=0$ repeats the runs of the model without episodes.
The only way a player is replaced in an open market is item 3: a trader who runs out of shares or
of cash leaves, and a new player takes the seat. No study replaces a trader who can still trade.

### 5.3 Sizes

The baseline market has 256 × 256 traders. The size series is 64², 128², 256², and 512² traders.
Square numbers keep the grid available at every size.

## 6. What the throwaway checks found

I ran five checks with the L16a code and one check with a simplified copy of its social step. The scripts are in
the session scratchpad and are not paper code. Every number in the table of this section comes from
few seeds and from small markets or the simplified copy, and each must be confirmed at 256² before the
paper states it. Section 6.1 gives what the pilots at 256² found, and section 6.2 gives the checks of
2026-12-11.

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

### 6.1 What the pilots at 256² found

The four pilots of section 7.5 ran the new code with the baseline settings of the pilot plan
(`docs/superpowers/plans/2026-12-10-pilots-256.md`): 256 × 256 = 65,536 traders, a starting budget of
1,000 USD and 10 shares for every trader, the chance $q=20/225$ that a new player is price-sensitive,
the news chance $\nu=0.01$, an entry mix with the lean $h=0$, the conformity $J=0$, and the Hold
preference $\mu=0$, and leaving when empty. The paragraphs of each pilot name the settings that the
pilot changed. The case counts include the replicates: each combination of settings ran with replicates
1 and 2, except the 14 cases of pilot 4 that moved one setting from the baseline, which ran replicate 1
only, and replicate $r$ uses graph seed $r$ and market seed $r$. The growth rate is the change in the
logarithm of the price over one step, and the volatility is the standard deviation of the growth rates.
Each pilot wrote a summary table with the measures of each case and a verdict table, which applies the
rule of the pilot plan to the summary table. Every number in section 6.1 comes from those tables or from
the saved runs. The report of each pilot (`task-6-report.md` to `task-9-report.md` in
`.superpowers/sdd/2026-12-10-pilots-256/`) holds the detail, and where a report differs from section
6.1, the numbers of section 6.1 are the confirmed ones. The reports are working files outside the
repository, so a clone of the repository does not hold them.

**Pilot 1: the social effect when traders leave when empty.** Pilot 1 asked whether the conformity $J$
changes the crash or the bubble that a lean $h$ of the entry mix causes when traders leave when empty,
as $J$ does under random turnover in the check of section 6. Its 144 cases ran 10,000 steps with the
lean $h=0$ and then 10,000 steps with a Sell lean $h=-0.5$ or a Buy lean $h=0.5$, on the
preferential-attachment graph and on the grid. The first set of cases ran leaving when empty and random
turnover at $J=0$, 2, and 4. The second set kept leaving when empty and changed one setting at $J=0$ and
2: the Hold preference $\mu=-1$ or 1, the news chance $\nu=0.05$ or 0.2, or a starting budget of 300 USD
and 3 shares or of 10,000 USD and 100 shares. The effect of $J$ in a replicate is the change in the
logarithm of the price over the lean, from the median price of the last 1,000 steps before the lean to
the median price of the last 1,000 steps of the lean, at $J$ minus the same change at $J=0$. The verdict
rule marks an effect of $J$ when the effects of both replicates are at least 0.2 in size and have one
sign. The table of pilot 1 gives the mean of the two replicate effects in the first set of cases.

Under random turnover, the verdict rule marks the effect of the conformity $J$ on the crash at $J=2$ and
4 on both graphs, with replicate effects of −1.08 to −2.13, and on the bubble at $J=4$ on both graphs,
with +0.51 to +0.82. At $J=2$ the effects on the bubble had one sign, but one replicate on each graph
lay below 0.2 (+0.19 and +0.31 on the preferential-attachment graph, +0.25 and +0.11 on the grid). When
traders leave when empty, the verdict rule marks an effect only at the budget of 10,000 USD and 100
shares after a Sell lean. When traders leave when empty, at every setting with a budget other than
10,000 USD and 100 shares, the mean of the two replicate effects lay between −0.16 and +0.15 and the
replicate effects between −0.17 and +0.16, and the largest effects with one sign in both replicates
were −0.13 to −0.17 at $J=2$ with the budget of 300 USD and 3 shares after a Buy lean, with the price
at $J=0$ still rising at step 20,000, and +0.14 and +0.16 at $J=4$ on the preferential-attachment
graph after a Sell lean. Under a Buy lean at the baseline budget with leaving when empty, the price
rose above 332 USD, peaked at 336 to 369 USD, and stayed near 332 USD in 34 of 44 cases (the median
price of the last 1,000 steps lay between 331.6 and 332.8 USD), and in the other 10 cases, at the Hold
preference $\mu=1$ and at $J=4$ on the preferential-attachment graph, the price was still rising at 262
to 301 USD at step 20,000. Wherever the price stayed near 332 USD at $J>0$, the price stayed there at
$J=0$ as well, so in those cases the effect of $J$ measures only small differences around 332 USD. With
the budget of 10,000 USD and 100 shares and a Sell lean, the mean effect is +0.36 on the
preferential-attachment graph and −0.42 on the grid, and in 7 of the 8 cases the price was still
falling fast at step 20,000 (the median price of the last 1,000 steps lay 18% to 29% below that of the
1,000 steps before), so the effect measures how far each fall had gone by then. With the same budget
and a Buy lean, the replicate effects were +0.61 and +0.02 on the preferential-attachment graph and
+0.10 and +0.01 on the grid, while the price at $J=0$ was still rising fast (the median price of the
last 1,000 steps lay 27% to 113% above that of the 1,000 steps before).

The two exit rules differ in the number of social traders who show an intention that they cannot back: a
trader at the Buy end of the ladder (color $K$) whose cash is below the price, or a trader at the Sell
end who owns no share. A trader shows the intention of its color to its followers in every step in which
its color reaches an end, whether or not the trader can place the order. Under random turnover such a
trader stays in the market until it leaves by chance, after 1,000 steps on average, and while its cash
stays below the price, or while it owns no share, its followers read an intention from it that does not
become an order each time its color reaches that end. At step 10,000, 3,063 to 3,995 social traders sat
at each end under random turnover, and 81% to 87% of them could not back their intention. When traders
leave when empty, a trader whose cash is below the price or who owns no share leaves at the end of the
step, and at step 10,000, 103 to 359 social traders sat at each end, every one of whom could back its
intention. The mean signal slope of the policies in the market (section 7.1) differed between the two
exit rules by at most 0.002, so leaving when empty keeps the preference for agreement that the
conformity $J$ puts into the policies. The bin of a social trader is the sum of the intentions (Buy 1,
Hold 0, Sell −1) of the traders it follows, rescaled to the range from −4 to 4 and rounded (section
5.1), and the pilots count the bin of each social trader as if the trader looked at every trader it
follows. When traders leave when empty, the news chance $\nu=0.2$ raised the share of social traders
who read a bin other than 0 over the last 1,000 steps before the lean from between 0.017 and 0.038 to
between 0.096 and 0.145, and the effect of $J$ stayed between +0.03 and +0.06. Up to the share of 0.145
that pilot 1 reached, the missing effect of $J$ when traders leave when empty therefore does not come
from social traders who read too few intentions.

Pilot 1 does not settle whether the social traders who cannot back their intention cause the effect of
the conformity $J$, because no case removes them under random turnover. Pilot 1 also does not settle
whether the effect of $J$ appears when traders leave when empty and as many social traders read a bin
other than 0 as under random turnover, where the share of social traders who read a bin other than 0
was 0.26 to 0.38, because with the news chance $\nu=0.2$ that share reached only 0.096 to 0.145. Nor
does pilot 1 settle how large the effect becomes with a longer lean, because the Sell-lean prices under
random turnover at $J=2$ and 4 were still falling at step 20,000. The tables are
`studies/pilots/results/pilot1-summary.csv` and `studies/pilots/results/pilot1-verdict.csv`.

| Exit rule | Lean $h$ | $J=2$, preferential attachment | $J=2$, grid | $J=4$, preferential attachment | $J=4$, grid |
|---|---|---|---|---|---|
| Random turnover | −0.5 | −1.12 | −1.31 | −1.92 | −2.12 |
| Random turnover | 0.5 | +0.25 | +0.18 | +0.60 | +0.76 |
| Leaving when empty | −0.5 | +0.10 | 0.00 | +0.15 | +0.04 |
| Leaving when empty | 0.5 | +0.01 | +0.02 | −0.11 | +0.01 |

**Pilot 2: the level that the price returns to.** Pilot 2 asked whether the level that the price returns
to after a temporary lean moves with the cash per share of a new player, the starting cash of a new
player divided by its starting shares. Its 144 cases ran 5,000 steps with the lean $h=0$, 2,000 steps
with $h=-0.5$, 0, or 0.5, and 18,000 steps with $h=0$, with the conformity $J=0$ and with the chance
$q=20/225$ or $q=0$ that a new player is price-sensitive, on the preferential-attachment graph and on
the grid. Six budgets set the cash per share (table of pilot 2). In four budgets, every trader starts
with the cash and the shares of the table. In the other two, the traders who enter before step 5,000
start with 1,000 USD and 10 shares, and the new players who enter after step 5,000 bring 2,000 USD or
500 USD with 10 shares. The end level is the median price over the last 1,800 steps, the ratio is the
end level divided by the cash per share of a new player, and each range of the table covers the three
leans, the two graphs, and the two replicates. The verdict rule passes a row when the ratios after a
Sell lean, no lean, and a Buy lean all lie between 0.8 and 1.25.

The price ended near the cash per share of a new player in every case: the ratio lay between 0.897 and
1.057, and 135 of the 144 ratios lay at or below 1. The verdict rule passes every row, so the ratio, not
the rule, carries the result. The level follows the cash per share, not the cash: with 2,000 USD and 20
shares for every trader, the price ended at 95.0 to 100.2 USD, against 182.3 to 199.9 USD with 2,000 USD
and 10 shares. When only the new players brought 2,000 or 500 USD, the price left its level of 97.6 to
100.1 USD before step 5,000 and ended at 182.9 to 198.5 USD or at 46.7 to 52.8 USD. In the four budgets
in which every trader starts with the cash and the shares of the table, with the chance $q=0$ that a new
player is price-sensitive, the return was faster after a Buy lean: the price covered half of the
distance from its price at the end of the lean to its end level in 324 to 1,355 steps after a Buy lean
and in 2,530 to 4,296 steps after a Sell lean.

The verdict table marks a row as still moving when the change in the logarithm of the median price
between the last two tenths of the last phase (1,800 steps each), averaged over the two replicates,
exceeds 0.01 in size. Pilot 2 does not settle the end level of two groups whose price still drifted
toward the cash per share at the end of the run, both with the chance $q=20/225$: every trader with 500
USD and 10 shares after a Sell lean, and new players with 500 USD and 10 shares after no lean or a Buy
lean. The verdict table also marks two rows with $q=0$ on the grid: 2,000 USD and 10 shares for every
trader after a Buy lean, and new players with 2,000 USD after a Sell lean. In those two rows the medians
of the last four tenths stayed between 190.0 and 199.9 USD, within 5% of the cash per share, but one
replicate of the first row rose by 2.4% in the last tenth, and in the second row replicate 1 rose by 4%
and fell again while replicate 2 fell by 3%. Pilot 2 held the conformity $J$ at 0, so it says nothing
about the effect of $J$ on the return. The tables are `studies/pilots/results/pilot2-summary.csv` and
`studies/pilots/results/pilot2-verdict.csv`.

| Budget | Cash per share of a new player (USD) | Ratio, $q=20/225$ | Ratio, $q=0$ |
|---|---|---|---|
| Every trader 1,000 USD and 10 shares | 100 | 0.921 to 0.997 | 0.915 to 0.999 |
| Every trader 2,000 USD and 10 shares | 200 | 0.922 to 0.978 | 0.911 to 1.000 |
| Every trader 500 USD and 10 shares | 50 | 0.897 to 0.996 | 0.922 to 0.983 |
| Every trader 2,000 USD and 20 shares | 100 | 0.950 to 1.002 | 0.954 to 0.991 |
| New players 2,000 USD and 10 shares | 200 | 0.916 to 0.962 | 0.914 to 0.992 |
| New players 500 USD and 10 shares | 50 | 0.934 to 1.057 | 0.988 to 1.000 |

**Pilot 3: volatility against market size.** Pilot 3 asked whether the volatility stops falling as the
market grows when the conformity $J>0$. Its 240 cases ran 10,000 steps with the lean $h=0$ at 64², 128²,
256², and 512² traders (4,096 to 262,144 traders), on the preferential-attachment graph and on the grid.
The closed market ran with the chance $q=20/225$ that a player is price-sensitive at $J=0$, 1, 2, 3, 4,
and 6 and with $q=0$ at $J=0$, 2, and 4, and leaving when empty and random turnover ran with $q=20/225$
at $J=0$, 2, and 4. Unless a sentence names other steps, every statistic uses steps 5,001 to 10,000. The
slope is the least-squares slope of the logarithm of the mean volatility against the logarithm of the
number of traders, and traders who decide independently give the slope −1/2. The net intention is the
Buy share minus the Sell share of the social traders in a step, and the scaled variance is the variance
of the net intention times the number of social traders. The growth of the scaled variance is its mean
at 262,144 traders divided by its mean at 4,096 traders, and social traders who decide independently
give a growth of 1. The verdict rule says that the volatility stops falling when the slope lies above
−0.25.

With price-sensitive traders, the volatility hardly fell with size under every exit rule and at every
conformity $J$, $J=0$ included: the 24 slopes with the chance $q=20/225$ that a player is
price-sensitive lay between −0.133 and +0.027. In the closed market at $J=0$, the part of the volatility
that the price-sensitive traders add (the square root of the difference between the variances of the
growth rates with $q=20/225$ and with $q=0$, with the same seeds) was 0.00139 to 0.00155 at every size,
and their part of the variance was 99.5% to 99.6% at 262,144 traders. The part of the volatility that
the price-sensitive traders add does not fall with size, and in pilot 4, in 16% of the steps of the
baseline market, nearly all of the price-sensitive traders who act in the step trade on the same side.
The verdict rule that the volatility stops falling is therefore true in every row with $q=20/225$, the
rows at $J=0$ included, and the scaled variance and the cases with $q=0$ carry the result (table of
pilot 3). Without price-sensitive traders, $J$ moved the slope only on the preferential-attachment
graph. Under every exit rule with $q=20/225$, and in the closed market with $q=0$, the scaled variance
on the preferential-attachment graph grew at every $J>0$. On the grid the scaled variance grew several
times over only when traders leave when empty, where the net intention followed the growth rate of the
step before (a correlation of 0.88 and 0.91 at $J=2$ and 4 and 262,144 traders).

Pilot 3 does not settle whether the growth of the scaled variance on the preferential-attachment graph
starts at a value of the conformity $J$ between 0 and 1, or whether the growth comes from the
most-followed traders of that graph. On that graph with the chance $q=0$, the two replicates at 262,144
traders differ by 4.3 and 5.0 times in the scaled variance at $J=2$ and 4, more than the growth of its
mean from 65,536 to 262,144 traders (3.3 and 4.3 times), so two replicates cannot show whether the
scaled variance still grows between those two sizes. Pilot 3 also does not settle whether the net
intention at $J\ge 1$ stays on one side: in 34 of the 112 closed-market cases with $J\ge 1$, the net
intention kept one sign in at least 95% of the steps, and in one case ($q=20/225$, $J=6$, 262,144
traders, preferential-attachment graph) the price fell to 45 USD with the lean $h=0$. Under random
turnover at $J=4$ on the preferential-attachment graph, the price swung between 41 and 177 USD with
$h=0$, and in one case the volatility over steps 2,501 to 5,000 was 2.1 times the volatility over steps
5,001 to 10,000, so 10,000 steps do not settle the volatility of that market. The tables are
`studies/pilots/results/pilot3-summary.csv` and `studies/pilots/results/pilot3-verdict.csv`.

| Market | $J$ | Slope, preferential attachment | Slope, grid | Growth of the scaled variance, preferential attachment | Growth of the scaled variance, grid |
|---|---|---|---|---|---|
| Closed, $q=0$ | 0 | −0.488 | −0.499 | 0.88 | 0.96 |
| Closed, $q=0$ | 2, 4 | −0.277, −0.219 | −0.495, −0.515 | 7.09, 10.06 | 0.98, 0.91 |
| Closed, $q=20/225$ | 0 | −0.038 | −0.037 | 0.93 | 0.98 |
| Closed, $q=20/225$ | 1 to 6 | −0.122 to −0.042 | −0.047 to −0.041 | 6.21 to 25.51 | 1.00 to 1.52 |
| Leaving when empty, $q=20/225$ | 0 | +0.008 | +0.022 | 1.02 | 1.04 |
| Leaving when empty, $q=20/225$ | 2, 4 | +0.027, +0.015 | +0.011, +0.006 | 8.26, 14.37 | 7.18, 19.56 |
| Random turnover, $q=20/225$ | 0 | −0.041 | −0.046 | 1.00 | 0.97 |
| Random turnover, $q=20/225$ | 2, 4 | −0.110, −0.133 | −0.042, −0.044 | 18.08, 32.31 | 1.09, 1.03 |

**Pilot 4: growth rates of the baseline market beside SPY.** Pilot 4 asked whether the baseline market
produces growth rates that are qualitatively like the one-minute growth rates of SPY, an exchange-traded
fund that tracks the S&P 500 index, with one step set beside one minute. Each of its 22 cases ran 30,000
steps. Unless a sentence names other steps, every statistic uses steps 10,001 to 30,000. Eight cases
ran the baseline market on the four graphs, and 14 cases moved one setting on the
preferential-attachment graph: the Hold preference $\mu=-1$, 1, or 2; the conformity $J=1$, 2, or 4; a
dealer that starts with 1 or 20 shares per trader in place of 5; the news chance $\nu=0.001$ or 0.05;
random turnover or the closed market; or the chance $q=0$ or $5/225$ that a new player is
price-sensitive. The realism test of the pilot plan calls a run
realistic when five statistics pass the limits of the table of pilot 4. A price-sensitive trader acts in
a step with the chance $\gamma=0.1$, so the expected number of acting price-sensitive traders in a step
is 0.1 times the number of price-sensitive traders. The net new orders of a step are the new Buy orders
minus the new Sell orders of the step.

No case passed the realism test. Every baseline case failed the largest autocorrelation of the growth
rates at lags 2 to 20 and the autocorrelation of the absolute growth rates at lag 50. The best cases
that moved one setting passed 3 of the 5 conditions, and no case passed the condition on the largest
autocorrelation. The growth rates of the baseline alternate in sign from one step to the next, and the
alternation goes with the price-sensitive traders: it disappears with the chance $q=0$ that a new player
is price-sensitive and remains at the conformity $J=1$, 2, and 4, where the lag-1 autocorrelation is
−0.94, −0.93, and −0.87, and with $q=5/225$, where the lag-1 autocorrelation is −0.87. The dealer fills
the orders of the price-sensitive traders in the step in which they place them (the queues were empty
at the end of every step). In 16% of the steps of the baseline, those whose absolute growth rate exceeds
half of its 99th percentile, nearly all of the acting price-sensitive traders trade on the same side:
the size of the net new orders of such a step is 0.92 to 0.93 times the expected number of acting
price-sensitive traders, against a mean size of about 25 orders in the other steps. The net new orders of a step correlate with the growth rate of the
step before at −0.955 to −0.956. With $q=0$ the growth rates have nearly normal tails, and the
volatility does not cluster. The realism test has no condition on the lag-1 autocorrelation, and its
kurtosis condition passes the baseline because the growth rates mix the other steps with the steps in
which the price-sensitive traders trade together, not because of fat tails: no baseline growth rate lies
more than 5 standard deviations from the mean, against 0.33% of the SPY growth rates.

The four graphs gave the same verdict. The means of the four graphs span less than the largest
difference between the two replicates of one graph in the excess kurtosis (0.063 against 0.110), the
largest autocorrelation at lags 2 to 20 (0.0019 against 0.0025), and the autocorrelation of the absolute
growth rates at lag 50 (0.012 against 0.022), and more in the autocorrelation of the absolute growth
rates at lag 10 (0.014 against 0.008) and the share of steps with no price change (0.00145 against
0.00085). The volatility differs by up to 9% between the graphs, in step with the share of the seats
that price-sensitive traders hold, averaged over steps 10,001 to 30,000: 0.158 to 0.159 on the random
and preferential-attachment graphs, and 0.167 to 0.174 on the grid and the small-world graph. In the
baseline, that share was 0.090 to 0.091 at step 1, close to the chance $q=20/225$ that a new player is
price-sensitive, 0.179 to 0.197 at step 10,000, and 0.135 to 0.154 at step 30,000, and the share was
still falling when the runs ended. With the news chance $\nu=0.001$ the share fell to 0.029 at step
30,000, and in the closed market and under random turnover the share stayed at about $q$.

Pilot 4 does not settle whether the conformity $J>0$ or a small news chance $\nu$ gives fat tails or
clustered volatility without price-sensitive traders, because no case crossed the chance $q=0$ with
another setting. Pilot 4 also does not settle what the realism test reads in a market whose volatility
no longer drifts, because in every baseline case the volatility of steps 20,001 to 30,000 was 12% to 16%
below the volatility of steps 10,001 to 20,000. The tables are
`studies/pilots/results/pilot4-summary.csv` and `studies/pilots/results/pilot4-verdict.csv`, and the
statistics of SPY are in `studies/pilots/results/spy-facts.csv`.

| Statistic | Limit of the realism test | SPY | Baseline, 8 cases | $q=0$ |
|---|---|---|---|---|
| Excess kurtosis of the growth rates (0 for normal draws) | above 1 | 162.5 | 3.38 to 3.53 | 0.29 |
| Largest absolute autocorrelation of the growth rates at lags 2 to 20 | below 0.05 | 0.015 | 0.880 to 0.883 | 0.100 |
| Autocorrelation of the absolute growth rates at lag 10 | above 0.05 | 0.344 | 0.031 to 0.052 | 0.018 |
| Autocorrelation of the absolute growth rates at lag 50 | above 0 | 0.281 | −0.174 to −0.144 | −0.003 |
| Share of steps with no price change | below 0.10 | 0.015 | 0.018 to 0.021 | 0.022 |
| Autocorrelation of the growth rates at lag 1 | none | 0.009 | −0.956 to −0.955 | 0.000 |
| Volatility per step (per minute for SPY) | none | 0.00041 | 0.0024 to 0.0026 | 0.00010 |

Together, the four pilots show what the price-sensitive traders and the social traders each do at these
settings. With price-sensitive traders, the volatility hardly falls with size at any conformity $J$
(pilot 3), and the growth rates alternate in sign at every $J$ that pilot 4 ran. In the closed market of
pilot 3 at $J=0$, the lag-1 autocorrelation of the growth rates (the mean of the two replicates on each
graph) is −0.68 to −0.72 at 4,096 traders and −0.96 at 262,144 traders. With the chance $q=0$ that a
player is price-sensitive, the alternation disappears. The conformity $J$ acts on the net intention of
the social traders: $J$ makes the scaled variance grow with the size of the market on the
preferential-attachment graph under every exit rule, and on the grid only when traders leave when empty
(pilot 3), and $J$ deepens a crash under random turnover (pilot 1). The level that the price returns to
after a lean follows the cash per share of a new player (pilot 2).

### 6.2 What the checks of 2026-12-11 found

Five checks stand behind the revision of 2026-12-11. Two of them read the saved runs of the pilots at
256². The other three ran throwaway scripts with the new code at 128 × 128 = 16,384 traders, with
leaving when empty and with the baseline settings of section 6.1 wherever a row of the table names no
other setting. The scripts are in the session scratchpad and are not paper code. Each number of the
three throwaway checks comes from one market size and from one or two runs, and each must be confirmed
at 256² (section 7.6) before the paper states it.

| Check | Setting | Result |
|---|---|---|
| Closed market, saved runs of pilot 3 | 256², no price-sensitive traders, uniform entry, both graphs, two replicates. | Over steps 9,001 to 10,000 the traders show 6,862 to 7,171 Buy and Sell intentions per step, and 86% to 89% of those intentions are rejected as orders, because the trader cannot pay for a share or owns no share (40% to 48% over steps 1 to 100). At step 10,000, 59% to 60% of the traders can buy, 59% to 60% can sell, and the price is between 98.6 and 99.7 USD. |
| Leaving when empty, saved run of pilot 1 | 256², preferential-attachment graph, uniform entry, replicate 1, the 10,000 steps before the lean. | The Buy share is 11.1% at step 2, 0.47% at step 100, and 0.27% on average over steps 9,001 to 10,000, against 5.5% under random turnover. In steps 1 to 100, 18,857 traders leave, and over steps 9,001 to 10,000, 17.5 traders leave per step. Every trader in the market at step 10,000 can buy and can sell. |
| Every signal Buy, or every signal Sell | The lean $h=20$ or $h=-20$ for every trader, 6,000 steps, with the chance $q=20/225$ and $q=0$ that a new player is price-sensitive. | With every signal Buy, the price is 181.9 USD at step 30 and 1,000.0 USD, the starting cash of a new player, at step 100 and at every later step that the check read. With every signal Sell, the price is 63.1 USD at step 30, 28.3 USD at step 100, 1.0 USD at step 1,000, and at most 0.2 USD at steps 3,000 and 6,000. With the lean $h=0$, the price is between 97.3 and 100.1 USD. The check read the price at steps 1, 10, 30, 100, 300, 1,000, 3,000, and 6,000. |
| Random episodes | Preferential-attachment graph, $q=0$, 6,000 steps, one run per case. The chance $\epsilon=0$, 0.0005, 0.002, or 0.005, the mean length $\lambda=10$, the Sell chance $p_{S}=0.5$, both variants, the conformity $J=0$ and 2. | Table of the random episodes. |
| Forced Sell episode | Preferential-attachment graph, $q=0$, two seeds. The 163 most-followed traders, or 163 random traders, are at the Sell end in steps 2,001 to 2,010. Each run has a twin run without the episode. The conformity $J$ runs from 0 to 3 in steps of 0.25 and $J=4$ for the most-followed traders, and $J=0$, 2, and 4 for the random traders. | Table of the forced Sell episode. |

**Random episodes.** Every statistic of the table uses steps 2,001 to 6,000. The share in an episode is
the share of the social traders who are in an episode in a step. The other traders at an end are the
social traders who are at an end of the ladder in a step and are not in an episode. The volatility, the
excess kurtosis, and the lag-1 autocorrelation are those of the growth rates.

| $J$ | $\epsilon$ | Variant | In an episode | Other traders at an end | Read a bin other than $0$ | Leave per step | Volatility | Excess kurtosis | Lag-1 autocorrelation |
|---|---|---|---|---|---|---|---|---|---|
| 0 | 0 | none | 0 | 0.62% | 1.7% | 6.1 | 0.00024 | 0.18 | 0.00 |
| 0 | 0.0005 | one end | 0.39% | 0.89% | 3.9% | 12.6 | 0.00034 | 0.01 | 0.26 |
| 0 | 0.0005 | new end in each step | 0.47% | 0.75% | 3.4% | 7.5 | 0.00034 | 0.05 | 0.00 |
| 0 | 0.002 | one end | 1.55% | 1.73% | 9.8% | 34.0 | 0.00055 | −0.03 | 0.39 |
| 0 | 0.002 | new end in each step | 1.84% | 1.09% | 9.5% | 12.5 | 0.00051 | 0.04 | −0.01 |
| 0 | 0.005 | one end | 3.80% | 3.09% | 18.9% | 72.2 | 0.00082 | −0.02 | 0.50 |
| 0 | 0.005 | new end in each step | 4.51% | 1.79% | 19.4% | 23.2 | 0.00076 | 0.00 | 0.01 |
| 2 | 0 | none | 0 | 0.66% | 2.0% | 6.4 | 0.00058 | 17.93 | 0.60 |
| 2 | 0.0005 | one end | 0.39% | 0.98% | 3.4% | 13.2 | 0.00097 | 20.04 | 0.77 |
| 2 | 0.0005 | new end in each step | 0.47% | 0.83% | 3.6% | 8.1 | 0.00070 | 8.34 | 0.50 |
| 2 | 0.002 | one end | 1.56% | 1.98% | 10.1% | 35.3 | 0.00194 | 8.90 | 0.86 |
| 2 | 0.002 | new end in each step | 1.84% | 1.28% | 9.3% | 14.0 | 0.00111 | 7.14 | 0.54 |
| 2 | 0.005 | one end | 3.81% | 3.74% | 20.3% | 75.4 | 0.00296 | 3.17 | 0.88 |
| 2 | 0.005 | new end in each step | 4.51% | 2.14% | 19.1% | 25.1 | 0.00167 | 4.14 | 0.56 |

Both variants give the other traders something to read: at the chance $\epsilon=0.005$, between 19% and
20% of the social traders read a bin other than $0$ in a step, against 1.7% to 2.0% without episodes.
The two variants differ in what follows. With one end per episode, 1.6 to 3.1 times as many traders
leave per step, more of the other traders are at an end, and at the conformity $J=0$ the growth rate of
a step follows the growth rate of the step before, with a lag-1 autocorrelation of 0.26 to 0.50. With a
new end in each step, that autocorrelation stays between −0.01 and 0.01 at $J=0$. At $J=2$ the growth
rates follow each other even without episodes (0.60), and one end per episode raises the volatility 1.7
to 5.1 times, against 1.2 to 2.9 times with a new end in each step. The check does not separate two
reasons why more of the other traders are at an end: followers who respond to a trader in an episode,
and new players, who trade more in their first steps than the traders who have stayed (with uniform
entry, 11.1% of the traders of a new market are at the Buy end at step 2). The forced episode separates
the two reasons with a twin run.

**Forced Sell episode.** The 163 most-followed traders receive 33,538 and 33,860 follow links from
traders outside the group in the two seeds, about half of the follow links of the graph, and the 163
random traders receive 437 and 723, about 1%. The Sell share of the other traders is the share of the
traders outside the group who are at the Sell end in a step, averaged over the 10 steps of the episode.
The Buy share is that of the whole market over the same steps. Each cell gives the two seeds.

| Group | $J$ | Sell share of the other traders | Buy share | Sell share in the twin run | Price at step 2,030 (USD) | Price in the twin run (USD) |
|---|---|---|---|---|---|---|
| Most-followed | 0 | 3.9%, 3.8% | 3.8%, 3.8% | 0.4%, 0.3% | 92.6, 94.3 | 96.3, 97.7 |
| Most-followed | 0.5 | 5.8%, 5.9% | 2.5%, 2.6% | 0.4%, 0.3% | 81.6, 83.9 | 98.6, 97.6 |
| Most-followed | 1 | 8.5%, 8.4% | 1.6%, 1.6% | 0.3%, 0.3% | 76.6, 73.2 | 99.8, 95.0 |
| Most-followed | 1.5 | 11.3%, 11.2% | 1.1%, 1.0% | 0.3%, 0.3% | 75.7, 69.6 | 98.7, 91.1 |
| Most-followed | 2 | 13.8%, 14.0% | 0.7%, 0.7% | 0.4%, 0.4% | 74.4, 70.5 | 98.0, 91.9 |
| Most-followed | 2.5 | 16.1%, 16.2% | 0.5%, 0.5% | 0.3%, 0.5% | 74.7, 72.4 | 98.4, 98.5 |
| Most-followed | 3 | 18.0%, 18.2% | 0.3%, 0.3% | 0.4%, 0.4% | 74.1, 69.4 | 98.0, 94.9 |
| Most-followed | 4 | 20.6%, 20.8% | 0.2%, 0.2% | 0.4%, 0.4% | 66.7, 64.8 | 88.7, 98.7 |
| Random | 0 | 0.5%, 0.4% | 0.5%, 0.4% | 0.4%, 0.3% | 92.8, 94.1 | 96.3, 97.7 |
| Random | 2 | 0.5%, 0.6% | 0.6%, 0.4% | 0.4%, 0.4% | 93.9, 87.7 | 98.0, 91.9 |
| Random | 4 | 0.6%, 0.9% | 0.9%, 0.8% | 0.4%, 0.4% | 84.6, 92.5 | 88.7, 98.7 |

Three results follow from the table. First, the group matters more than any other setting of the check:
163 traders at the Sell end move the other traders only when the 163 traders are widely followed.
Second, the conformity $J$ sets the direction of the response. At $J=0$ the other traders sell and buy
in equal numbers, so the episode makes them trade without a direction, and as $J$ grows the selling
grows and the buying disappears. Third, the response is graded. The Sell share of the other traders
rises by 0.9 to 1.4 points for each step of 0.25 in $J$ between 0 and 3 (the rows between those of the
table lie between their neighbors), and no value of $J$ switches the selling on.

The check leaves three things open. Between $J=1$ and $J=3$ the price at step 2,030 no longer falls
with $J$ while the Sell share keeps rising, and the check does not show why. In the 20 steps after the
episode, the Sell share of the whole market lies between 1.3% and 2.9% for $J$ up to 3, below its level
during the episode and above the 0.3% to 0.6% of the twin run in steps 2,001 to 2,010, and the price at
step 2,030 lies below the price at step 2,010 at every $J\ge 0.75$, so the selling continues after the
episode ends. The check does not show whether the followers of the followers sell. The check also ran no
Buy episode, no other graph, no market with price-sensitive traders, and no mix of two kinds of policies
of the kind that gave the threshold of the previous paper.

**Why the market goes quiet when traders leave when empty.** The rules of section 5.1 give the reason,
and the calculation of this paragraph is mine. The resting signals of a policy are its signals at bin
$0$, one for each middle color. A social trader who reads bin $0$ and gets no news moves by its resting
signals alone, so its colors repeat. With 5 colors, a trader whose resting signals at the colors $0$
and $1$ are both Buy goes from color $0$ to the Buy end again and again and places a Buy order each
time. A trader whose resting signals at the colors $0$ and $-1$ are both Sell does the same at the Sell
end. A trader with any other resting signals never reaches an end. With uniform entry, 1/9 of the new
social players are of the first kind, 1/9 are of the second kind, and 7/9 are of the third kind. The
traders of the first two kinds trade on one side only, run out of cash or of shares, and leave, and of
the new social players who take their seats, 1/9 are again of each of the two kinds. The traders of the
third kind
stay, and they reach an end only after news or after they read a bin other than $0$. One number of the
saved run of pilot 1 agrees with the calculation exactly: the Buy share at step 2 is 11.1%, which is
1/9. The calculation gives about 13,200 leavers among the first social players, 2/9 of 59,571, and
18,857 traders leave in the first 100 steps, a count that also holds new players of the first two kinds
and price-sensitive traders. No run has yet compared the resting signals of the traders who leave with
those of the traders who stay, because the pilots saved no rows of leavers.

The same calculation links the policies of the new players to the price. A lean $h$ of the entry mix
changes the two shares of 1/9, so the new players who buy again and again outnumber the new players who
sell again and again, or the reverse. Each order is for one share, so a new player with a starting cash
of 1,000 USD can pay for three shares while the price is below 333.3 USD and for two shares above it.
In pilot 1, with that starting cash and the Buy lean $h=0.5$, the price peaked at 336 to 369 USD, and
the median price of the last 1,000 steps lay between 331.6 and 332.8 USD in 34 of 44 cases. With every
signal Buy the price stopped at 1,000.0 USD. My guess is that the price under a Buy lean stops at the
starting cash of a new player divided by a whole number, and that the level of the price against the
lean $h$ is a staircase. No run has tested the guess.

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
- **Resting signals of a policy:** the resting signals of its base rules, one for each middle color.
  The resting signals say whether a trader who reads bin $0$ and gets no news reaches the Buy end again
  and again, reaches the Sell end again and again, or reaches neither end (section 6.2).
- **Share of social traders who read a bin other than $0$:** counted in a step as if each trader
  looked at every trader that it follows, as in the pilots.
- **Share of intentions that become orders:** the Buy and Sell orders that social traders place in a
  step, divided by the number of social traders at an end in that step.
- **Response to an episode:** the Sell share and the Buy share, in the steps of a forced episode, of
  the social traders outside the group of the episode, each minus the same share in the twin run
  without the episode. The response is given for the traders who follow at least one trader of the
  group and for the traders who follow none. For random episodes, which have no twin run, the response
  compares the traders who follow a trader in an episode in a step with the traders who follow none.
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
- For episodes (section 5.2, item 9): in the row of each step, the number of social traders in an
  episode at each end, the number of orders that those traders place, the number of social traders who
  read a bin other than $0$, and the Sell share and the Buy share of the traders who follow a trader in
  an episode. In the row of each leaver, whether the leaver was in an episode. In each snapshot, the
  end and the remaining steps of every episode. For a forced episode, the traders of the group and
  their followers.

These records are enough to draw any of the four network pictures of section 7.4.

### 7.3 The figures (updated 2026-12-13)

The plan proposes six figures and leaves the seventh open. In each proposed market, a social trader
reads only the colors displayed in the preceding step by the traders it follows. The studies use five
colors and group the neighborhood reading into five bins. On reaching the Buy end with enough cash
or the Sell end with a share, a social trader can submit a limit order for one share. A buy order
can fill at or below its limit price, and a sell order can fill at or above its limit price. While
the order waits, the social trader continues to display the same end color and submits no further
order. Figures 2 and 3 use a limit-price tolerance of 0.2% and order patience of five steps.

Order patience $\tau$ is a hyperparameter shared by all traders in a run. The study setting
`patience` takes a positive whole number of steps and defaults to five. The submission step counts
as the first step in which the order can fill. An order submitted at step $s$ can fill through step
$s+\tau-1$. If the order is still waiting at step $s+\tau$, the market cancels it before matching
orders or trading with the dealer.

During a random or forced episode, a trader with a pending order keeps its original side, limit price,
and expiration step. Followers continue to see the same end color while the order waits, even if the
episode changes direction or ends. The current simulator can cancel a pending buy at the start of a
forced panic, so the forced-episode study still needs to preserve that order. Figures 2 and 3 use markets of social
traders only, with two starting markets on each of the four graph types. The episode figures still
need runs with visible colors and limit orders.

| Fig. | Study | Design | Figure | Evidence today |
|---|---|---|---|---|
| 1 | **The model.** | Schematic of the social graph and the market. | Follow a social trader from the colors it observes through its decision rule to a buy or sell limit order. Show the color its followers see while the order waits, how the order fills with another trader or the dealer, when a waiting order expires, and where traders leave and enter. The proposed episode is marked separately. | None needed. |
| 2 | **Who stays.** Question 2. | Uniform entry at 256² on the four graphs, with the closed market, random turnover, and leaving when empty. Every leaver is recorded. | Show the same 96 connected seats of the preferential-attachment market at steps 200, 400 and 1,600 under each exit rule. On the same graph, show what changes when incoming traders temporarily favor Buy or Sell. Color gives the displayed state. Shape identifies seats that completed a purchase, a sale or both in the last ten steps. | When traders left because they could no longer buy or sell one share, rules that repeatedly reached Buy or Sell under a neutral reading and no news accounted for 35.6% of departures and 0.8% of traders seated at step 1,600, averaged over the eight markets. With random turnover the shares were 22.1% and 22.2%. [Figure 2](../../../studies/figures/results/figure-2.pdf) |
| 3 | **Entry sets the price.** Question 1. | Leaving when empty. The lean $h$ of the entry mix changes at one step, for good or for a chosen number of steps, at several values of both signs. The starting cash and the starting shares of the new players vary. | Show the five individual price paths for the markets in figure 2. Mark the network snapshot times on the paths with uniform entry and temporary Buy and Sell shifts. Use a narrower price scale for the three exit rules under a uniform starting mix, and show the one-step price growth rates during the entry shift. | With 1,000 USD and 10 shares per entrant, the median across markets of the mean price over steps 1,501 to 1,600 was 28.94 USD at a permanent Sell lean of −0.5, 97.90 USD at a lean of zero, and 498.95 USD at a permanent Buy lean of +0.5. When either shift lasted 400 steps, the mean price over the last 100 steps was within 4.4% of its matched control in every market after 5,000 steps of uniform entry. [Figure 3](../../../studies/figures/results/figure-3.pdf) |
| 4 | **Episodes in a quiet market.** Question 3. | Leaving when empty, four graphs. Random episodes at several chances $\epsilon$, in both variants, with the conformity $J=0$ and $J>0$. | The share of social traders whose reading of visible colors falls outside bin $0$. The colors displayed and the limit orders submitted by followers of a trader in an episode. The volatility and the lag-1 autocorrelation of the growth rates. Compare episodes that keep one direction with episodes that draw a direction at each step. A trader can act on a new direction after its outstanding order fills or expires. | The throwaway check of the random episodes: 16,384 traders, one graph, one run per case. |
| 5 | **Who is followed, and how the followers respond.** Question 3 and the claim of section 1.3. | Leaving when empty, four graphs. A forced Sell episode or a forced Buy episode in groups of equal size, ranked from the most-followed traders down to average traders, with the conformity $J$ from 0 up. Each run has a twin run without the episode. | The response against the total followers of the group. The response against the conformity $J$. The price beside the price of the twin run. A network picture showing the colors followers display during one forced episode, alongside counts of limit orders filled between traders and by the dealer. | The throwaway check of the forced Sell episode: 16,384 traders, one graph, two seeds. The L16a check of section 6. No Buy episode has run. |
| 6 | **Growth rates beside SPY.** Does the market with episodes produce realistic growth rates? | Long runs at 256² on each of the four kinds of graphs, beside SPY one-minute growth rates within each trading day. | A growth-rate trajectory of the market beside one of SPY; the distributions of growth rates; the correlation of growth rates, and of their absolute values, against the lag. | None in favor. No case of pilot 4 was realistic. In the check of the random episodes, the lag-1 autocorrelation of the growth rates is 0.26 to 0.88 with one end per episode, and 0.50 to 0.60 at $J=2$ without episodes or with a new end in each step, against 0.009 for SPY. Open item of section 10. |
| 7 | **Open: a mix of two kinds of policies.** The threshold of the previous paper. | A share $f$ of the traders draws its policies from a second entry mix, and $f$ is swept. The entry mix of the package has one set of settings, so this study needs a change to the model. | The response to a forced episode, and the level of the price, against the share $f$. | None. A pilot of section 7.6 decides whether the figure exists. Open item of section 10. |

Figures 2 to 5 use leaving when empty, the exit rule of section 5.2, item 3. Figures 2 and 3 also
show the closed market and random turnover. Both figures follow one preferential-attachment market
(seed 11). Their accompanying tables give results for two seeds on each of the four graph types.
Figure 6 compares all four graph types for the first half of the claim of section 1.3, and figure 5
carries the second half. Whether figures 4 and 5 include price-sensitive traders remains open.

Supplemental Information, one figure or table each: the closed market over the lean $h$ and the
conformity $J$ on four graphs (figure 2 of the first plan); the comparison of the conformity $J=0$ with
$J>0$ under a lean of the entry mix, with random turnover and with leaving when empty (figure 6 (a) of
the first plan and pilot 1); the size series, with the scaled variance of the net intention (figure
6 (c) of the first plan and pilot 3); the chance $\epsilon$, the mean length $\lambda$, and the Sell
chance $p_{S}$ of the episodes; the reference settings matched to SPY one-minute growth rates
(volatility, weight of the tails, and how long volatility persists; free settings $\mu$, $J$, the
dealer's depth, and $\nu$); dealer depth, fill limit, and order patience $\tau$; update timing; ladder length $K$;
attention weights; bin rounding; a lean that depends on the color; a forced panic on the L16a settings
for comparison with the lecture.

#### 7.3.1 The first plan (2026-12-09)

Sections 6.1 and 7.5, the pilot plan, and the items of section 10 that name a pilot use the figure
numbers of the first plan.

| Fig. | Study | Design | Figure |
|---|---|---|---|
| 1 | **The model.** | No runs. | Schematic: graph, ladder, a rule drawn from the entry mix, queues and dealer, leaving and entering. |
| 2 | **Closed market with drawn rules.** How do the lean $h$ and the conformity $J$ of the entry mix set the state of a market that no one enters or leaves? | Sweep $h$ and $J$ on four graphs at 256², about 5 seeds. | Maps of Buy share, Sell share, final price, and step-to-step correlation of net intentions. |
| 3 | **Open market with uniform entry.** Which traders survive? | Uniform entry with leaving when empty, against random turnover and against the closed market. Social and price-sensitive new players. | Policies of the traders who stay against the policies of new players; age at leaving; trading and budgets, closed beside open. |
| 4 | **Growth rates beside SPY.** Does the baseline market of figure 3 produce realistic growth rates? | Long runs of the baseline market at 256² on each of the four kinds of graphs, beside SPY one-minute growth rates within each trading day. | A growth-rate trajectory of the market beside one of SPY; the distributions of growth rates; the correlation of growth rates, and of their absolute values, against the lag. |
| 5 | **The entry mix leans toward Sell or Buy.** | Shift $h$ of the entry mix at one step, for several values of $h$ of both signs. | Price, mean signal of the policies in the market, and leavers over time; the rise and fall of the bubble. |
| 6 | **The social side.** How much of a crash or a bubble comes from traders following each other? | (a) The same shift of the entry mix with $J=0$ and $J>0$, on four graphs. (b) A forced panic (section 5.2, item 8) among the most-followed traders or among average traders, with $J=0$ and $J>0$. (c) Volatility against market size for $J=0$ and $J>0$. | Depth and speed of the crash, height of the bubble; volatility against the number of traders. |
| 7 | **What brings the price back.** | A forced panic (section 5.2, item 8), in a closed market and in an open market. A temporary lean of the entry mix, which exists only in an open market. Varied: the share of price-sensitive traders, $J$, the cash per share that a new player brings. | Excursion, half-return time, and overshoot; closed beside open. |

The revision of 2026-12-11 keeps or moves each study of the first plan. Figure 1 stays and gains the
episode. Figure 2 goes to the Supplemental Information. Figure 3 becomes figure 2. Figure 4 becomes
figure 6. Figure 5 becomes figure 3, together with the level that the price returns to, from figure 7.
Figure 6 (a) goes to the Supplemental Information, because the author dropped its question (section 1).
Figure 6 (b) becomes figure 5, and the forced panic of figure 7 joins it. Figure 6 (c) goes to the
Supplemental Information.

### 7.4 Network figures (open)

The author wants network figures and has not chosen a style. Four mockups exist in
`.superpowers/brainstorm/98727-1796831617/content/`: a small companion market, a sampled
neighborhood of the large market, the whole market with the most-followed traders in the middle,
and a network of groups. The choice waits until real runs exist. The records of section 7.2 serve
all four. A forced episode among the most-followed traders (figure 5) is the event that the network
picture shows. (My proposal.)

### 7.5 Pilots before the campaigns

Four pilots at 256² tested whether figures 4, 6, and 7 of the first plan (section 7.3.1) can carry
their claims. Section 6.1 gives the cases, the verdict, and the numbers of each pilot.

1. **The social effect when traders leave when empty.** The check of section 6 found no effect of the
   conformity $J$ once traders leave when empty, and a large effect under random turnover. Pilot 1
   found the large effect under random turnover at 256² on the preferential-attachment graph and on the
   grid. Under random turnover, the effects of $J$ on the crash at $J=2$ and 4 and on the bubble at $J=4$
   were at least 0.2 in size with one sign in both replicates and on both graphs. When traders leave
   when empty, only the budget of 10,000 USD and 100 shares after a Sell lean gave an effect of that size
   in both replicates, with opposite signs on the two graphs and with the prices still moving fast at
   step 20,000. When traders leave when empty, at every setting with a budget other than 10,000 USD
   and 100 shares, the largest effects with one sign in both replicates were −0.13 to −0.17 at $J=2$
   with a starting budget of 300 USD and 3 shares after a Buy lean, with the price at $J=0$ still
   rising, and +0.14 and +0.16 at the baseline budget ($J=4$, preferential-attachment graph, Sell
   lean). This design guessed that trading is too thin after traders leave for a trader to read any
   intention, and the guess fails within the range that pilot 1 reached: the news chance $\nu=0.2$
   raised the share of social traders who read a bin other than 0 to between 0.096 and 0.145 and did
   not bring the effect back. The two exit rules differ in the number of social traders who show an
   intention that they cannot back, which random turnover keeps and leaving when empty removes; pilot 1
   does not test whether those traders cause the effect.
2. **The level that the price returns to.** New players bring 1,000 USD and 10 shares, which is 100
   USD per share, and the price returns to about 100. Pilot 2 changed the cash and the shares of new
   players and of every trader, and in every case the price ended at 0.897 to 1.057 times the cash per
   share of a new player, from 50 to 200 USD per share.
3. **Volatility against market size.** In pilot 3, in the closed market with the conformity $J=0$ and
   no price-sensitive traders, the volatility fell with the slopes −0.488 and −0.499 on the two
   graphs, close to the slope −1/2 of traders who decide independently. With price-sensitive traders,
   the volatility hardly fell with size at any $J$. The effect of $J$ showed in the scaled variance of
   the net intention, which grew with size on the preferential-attachment graph at every $J>0$ under
   every exit rule, and on the grid only when traders leave when empty.
4. **Growth rates of the baseline market.** Pilot 4 compared the tails of the growth rates, the
   correlation of growth rates, and the correlation of their absolute values with SPY. An earlier test
   of a ladder market (November 19, 2026, 32 × 32 traders, Rule 19280) found fat tails and persistent
   volatility, with 27% of steps showing no price change. At 256², no baseline case and none of the 14
   cases that moved one setting from the baseline was qualitatively realistic. The growth rates of the
   baseline market alternate in sign from step to step, so the largest autocorrelation of the growth
   rates at lags 2 to 20 fails its limit. The share of steps with no price change, 1.8% to 2.1%, lies
   below the limit of 10% of the realism test, while the earlier test had 27%.

Before the pilots, this design planned to rebuild figure 6 around random turnover and the forced
panic, and to have the author decide the title claim again, if pilot 1 found no social effect under
any setting. Pilot 1 found an effect of the conformity $J$ at least 0.2 in size with one sign in all
four replicate effects of the two graphs only under random turnover. The revision of 2026-12-11 dropped
the question of figure 6 (a) of the first plan (section 1), and the title stays an open item of section
10.

### 7.6 Pilots of the revision

The first two pilots used 65,536 social traders on each of the four graph types. Section 7.3 links
the results. The remaining four pilots require the episodes and records described in section 7.2.
Each pilot uses the four graphs and at least two replicates wherever its item names no other number.

1. **Who stays (figure 2).** The pilot recorded every departure under the three exit rules and
   compared the rules of departing traders with the rules of traders still seated at step 1,600.
2. **The price after a change in entry (figure 3).** The pilot varied the lean of incoming rules
   from −0.5 to +0.5 in increments of 0.25 and compared two budgets for new players. Each temporary
   shift shared its first 400 steps with the corresponding permanent shift. Finer increments would
   be needed to resolve the proposed price staircase.
3. **Random episodes (figure 4).** Random episodes at 256² under the limit-order rule of section 7.3, with the response
   measured among the traders who follow a trader in an episode, so that new players do not count as a
  response. The pilot compares each trader's starting shares with the number of sell orders that
  actually fill during the episode.
4. **Forced episodes (figure 5).** Forced episodes under the same limit-order rule, with both ends, groups from the
   most-followed traders down to average traders, at least four replicates, and markets with and
   without price-sensitive traders. The pilot records the dealer's fills and the queues, to show why
   the price 20 steps after the episode stopped falling with the conformity $J$ between $J=1$ and
   $J=3$ in the check of section 6.2, and measures the response of the followers of the followers.
5. **A mix of two kinds of policies (figure 7).** A share $f$ of the traders draws its policies with a
   conformity $J>0$, or uses one base rule that copies the traders it follows, and the other traders
   draw uniformly. The pilot sweeps $f$ and asks whether the response to a forced episode switches on
   at a value of $f$. The same pilot runs a longer ladder, with 7 and 9 colors, on which a trader needs
   more Sell signals to reach the Sell end.
6. **Growth rates with episodes (figure 6).** The realism test of pilot 4, with a condition on the
   lag-1 autocorrelation added, on markets with episodes and no price-sensitive traders.

## 8. Order of work

Steps 1 to 3 are done, and the revision of 2026-12-11 adds steps 4 to 6.

1. This design.
2. The design and plan of the new code. The first tasks after the core are a test that a run
   repeats from its seed and a test that the time per step grows in proportion to the number of
   traders.
3. The four pilots of section 7.5.
4. The author's approval of the revision of 2026-12-11.
5. The plan and the code of the episodes and of the records of section 7.2 in the package. The first
   test is that a market with the chance $\epsilon=0$ repeats the saved runs of the pilots.
6. The six pilots of section 7.6, and the author's decisions on figures 6 and 7.
7. The campaigns for figures 2 to 7 and the Supplemental Information.
8. The figures, with the network style chosen from real runs.
9. The Documenter.jl site on `gh-pages`, which the submission requires, with the episodes added to
   its description of the model, and the archive of the code release with a DOI.
10. The arXiv manuscript.
11. The journal version in the format of npj Complexity.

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

Items of the revision of 2026-12-11:

- Whether the author approves the revision: the three questions of section 1, the episodes of section
  5.2, item 9, and the figures of section 7.3.
- Whether the threshold of the previous paper stays at the center of this paper, and what figure 7
  holds. The forced-episode check of section 6.2 found a graded response to the conformity $J$ and no
  threshold. No check has run a mix of two kinds of policies, a longer ladder, or the lean $h$ in fine
  steps. My proposal is that pilots 2 and 5 of section 7.6 decide: if neither finds a threshold, the
  paper reports the graded response, and the main text has six figures.
- Whether figures 3 to 5 run with price-sensitive traders. With the chance $q=20/225$ that a new player
  is price-sensitive, the growth rates alternate in sign and the volatility does not fall with the size
  of the market (pilots 3 and 4). My proposal is $q=0$ in figures 3 to 5, with $q=20/225$ beside it in
  figure 2 and in the Supplemental Information, until the item of this section on the price-sensitive
  traders is decided.
- Which traders can have an episode. My call in section 5.2, item 9 is any social trader. The other
  choice is a fixed set of traders who alone have episodes.
- What the paper calls a trader in an episode. The author's word is "irrational", and the field's
  closest term is a noise trader (section 1.1). My proposal is to describe the episode in plain words
  and to cite the papers on noise traders once those papers are read.
- The values of the chance $\epsilon$, the mean length $\lambda$, and the Sell chance $p_{S}$ of the
  episodes. Pilot 3 of section 7.6 sets the three values.

Items from before the revision:

- Whether the paper takes the statistical-physics route as well (a mean-field theory, a version of the
  model in which a trader redraws its signals in every step, and a finite-size analysis). The route
  needs a sharp boundary in figure 2 of the first plan that sharpens with market size. Without one,
  this route is closed. Pilot 3 (section 6.1) swept the conformity $J$ in the closed market at the lean
  $h=0$, the $J$ axis of that figure, and found no sharp boundary between $J=1$ and $J=6$: on the
  preferential-attachment graph the scaled variance of the net intention grew with the number of
  traders at every $J$ from 1 to 6 that it ran, and on the grid with the chance $q=0$ that a player is
  price-sensitive it stayed flat up to $J=4$. Pilot 3 does not settle whether the growth starts at a
  threshold between $J=0$ and $J=1$, or whether the net intention at $J\ge 1$ stays on one side. The
  pilot 3 author recommends not taking the route on the present data, and names the runs that would
  show where the growth starts and whether it needs most-followed traders: the closed market with
  $q=0$ on the preferential-attachment graph at $J=0.25$, 0.5, 0.75, 1, and 1.5, the same runs on the
  random graph, in which no trader collects many followers, and at least six replicates at the two
  largest sizes, with the graph seeds crossed with the market seeds.
- The exit rule of figure 6 (a) of the first plan, a comparison that the revision moves to the
  Supplemental Information. Pilot 1 found an effect of the conformity $J$ on a crash of at least
  0.2 in size with one sign in all four replicate effects of the two graphs only under random turnover
  (section 6.1), and the pilot 1 author recommends random turnover for panel (a). The same author
  recommends the Sell lean, or a higher starting cash for the Buy lean, because a Buy lean under
  random turnover at $J=4$ raised the price to the 1,000 USD starting cash of a new player in 3 of 4
  cases; $J=2$ or a longer first phase, because at $J=4$ on the preferential-attachment graph the price
  swung between 63 and 179 USD before the lean; a depth of the crash read a fixed number of steps after
  the lean starts, because the Sell-lean prices under random turnover at $J=2$ and 4 were still falling
  at step 20,000; and all four graphs, because pilot 1 ran two.
- The design of figure 6 (c) of the first plan, which the revision moves to the Supplemental
  Information. The pilot 3 author recommends the closed market with the chance $q=0$
  that a player is price-sensitive, whose slopes at the conformity $J=0$ (−0.488 and −0.499) are close
  to the slope −1/2 of traders who decide independently; the scaled variance of the net intention
  beside the volatility; the market with $q=20/225$ beside the market with $q=0$ or in the
  Supplemental Information, to show why the volatility of the baseline market does not fall with size;
  at least six replicates at the two largest sizes on the preferential-attachment graph, where two
  replicates differ by 4 to 5 times in the scaled variance; and the change of the slope from $J=0$
  beside the slope, in place of the verdict rule that the volatility stops falling.
- The design of figure 7 of the first plan, whose study of the level that the price returns to is
  now part of figure 3. The pilot 2 author recommends that every trader start with 500, 1,000, or
  2,000 USD and 10 shares (50, 100, and 200 USD per share), with every trader at 2,000 USD and 20
  shares as the control that separates the cash per share from the cash; both signs of the lean,
  because with the chance $q=0$ that a new player is price-sensitive the price took 2,530 to 4,296
  steps to cover half of the way back after a Sell lean and 324 to 1,355 steps after a Buy lean; a
  first phase of 10,000 steps, because with 500 USD per trader and $q=20/225$ the price still fell at
  step 5,000; and a last phase of 36,000 steps, about five times the longest half-return time of 7,324
  steps, so that the prices with $q=20/225$ after a Sell lean either reach the cash per share or level
  off below it. As the single number of the figure, the same author recommends the ratio of the end
  level to the cash per share in the 32 runs with no lean of those four budgets, 0.911 to 1.002,
  beside the difference between the end levels of the two replicates of those runs (0.9% at the median
  over the 16 pairs of replicates), which is smaller than the shortfall of up to 9%. Pilot 2 held the
  conformity $J$ at 0, so no pilot has tested the $J$ axis of that figure.
- Whether the model changes so that the price-sensitive traders do not all act on the same price one
  step late. The pilot 4 author recommends this change as the smallest one that could remove the
  alternation of the growth rates. Each price-sensitive trader could read the price with its own delay
  or its own noise; the chance $\gamma=0.1$ that a price-sensitive trader acts in a step could fall
  until the expected number of acting price-sensitive traders, about 1,000 in the baseline, comes
  close to 17, the number of one-share orders on one side whose net would move the price by the
  volatility of the market with the chance $q=0$ that a new player is price-sensitive (0.00010 per
  step); or the band decision could use a price that the trader's own order cannot reverse in one step.
  The alternation disappears at $q=0$ and remains at $q=5/225$, where the largest autocorrelation of the
  growth rates at lags 2 to 20 is 0.678. A pilot of $\gamma$, the averaging windows of the moving
  averages, and the widths of the bands at $q=20/225$ would test the change.
- What the paper says about realism beside SPY. No case of pilot 4 passed the realism test (section
  6.1), so no case that pilot 4 ran meets the requirement of section 4, item 2, or provides the
  reference settings matched to SPY that the Supplemental Information lists (section 7.3). The pilot 4
  author recommends that figure 4 of the first plan, now figure 6, show the baseline market beside SPY
  with the answer that the market
  is not realistic at these settings, and that the paper not claim fat tails, clustered volatility,
  uncorrelated growth rates, a match of any setting that pilot 4 moved, one step as one minute, or a
  stationary market, because the volatility of steps 20,001 to 30,000 is 12% to 16% below that of
  steps 10,001 to 20,000 in every baseline case. The same author recommends a lag-1 condition and a
  tail measure in the realism test; the share of price-sensitive traders beside the chance $q$ that a
  new player is price-sensitive in every result, because under leaving when empty that share, averaged
  over steps 10,001 to 30,000, lay at 0.4 to 3.9 times $q$ across the cases of pilot 4 with
  $q=20/225$; and a follow-up that crosses $q=0$ with the conformity $J=2$ and 4 and with the news
  chance $\nu=0.001$, to find out whether the social traders alone give fat tails or clustered
  volatility.
- Whether the paper repository can include the SPY one-minute data
  (`lectures/week-13/L13b/advanced/one_minute/data/SPY-OHLCV-1-min-2025-2026.jld2` in
  `CHEME-5660-CourseRepository-Fall-2026`), or only statistics computed from it.
- The title.
