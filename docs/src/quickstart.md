# Quick start

```@meta
CurrentModule = SocialGraphMarkets
```

This example builds an open market of ``64 \times 64 = 4{,}096`` traders on a preferential-attachment
graph and runs it for 1,000 steps with uniform entry, the entry mix in which every base rule is equally
likely. It then changes the entry mix so that the new players draw base rules that favor Sell signals,
runs the market for 1,000 more steps, and reads the records. The code runs when the site is built, so
every output on this page comes from the package. To run the example yourself, install the package (see
[Install](@ref)), start Julia with `julia --project=. --startup-file=no` in the folder of the project
that holds the package, and run the code blocks in order. The page [The model](model.md) defines every
term and symbol that this example uses.

## Build the market

The social graph comes first. Its settings choose the preferential-attachment graph, the mean 4 of the
Poisson number of traders that each trader follows, attention weights drawn between 0.5 and 1, and the
seed 1 of the graph. The setting `rewire` matters only for the small-world graph. The function
`followercounts(graph)` counts the followers of each trader, and the largest count belongs to the
most-followed trader:

```@example quickstart
using SocialGraphMarkets

N = 64 * 64 # the number of traders
graph = build(MySocialGraphModel, (kind = PreferentialSocialGraph(), number_of_traders = N,
    mean_followed = 4, attention = (0.5, 1.0), rewire = 0.1, seed = 1));
followers = followercounts(graph);
maximum(followers)
```

On the grid, by contrast, every trader has exactly 4 followers. The dealer comes next. The dealer starts
at the price ``P_0 = 100`` with the depth ``d = 5`` shares per trader, and its fill limit per trader of
10 orders per 225 traders gives the fill limit ``\Lambda = 182`` orders per step for 4,096 traders. The
entry mix draws base rules for nine bins and the largest step ``D = 1``, the setting `maxstep = 1`,
under which a base rule moves a social player one color at most in a step (see
[The base rule, the rule number, and the policy](@ref)). The entry mix sets the lean ``h_s``, the
conformity ``J_s``, and the Hold preference ``\mu_s`` of every middle color to 0, which is uniform entry,
and gives each new player the chance ``q = 20/225`` to be price-sensitive.

The market uses ``C = 5`` colors, nine bins, the largest step ``D = 1``, the news chance
``\nu = 0.01``, the patience ``\tau = 5`` steps, the activity chance ``\gamma = 0.1``, averaging windows
from 10 to 40 steps, band widths from 1 to 2, the starting cash 1,000, and the starting shares 10. Its
social players read the intentions of the traders they follow, the reading `ReadIntentions()`. The bin
rounding `RoundHalfTowardZero()` decides a tie between two bins toward bin 0 (see
[Ties and the bin rounding](@ref)). Under the fill rule `FillAtAnyPrice()`, every order can trade at any
price. The nine bins, the largest step ``D = 1``, the reading, and the fill rule are those of the market
of the CHEME 5800 L16a lecture. The exit rule `ExitWhenEmpty()` makes the market open. At the end of
each step, every player who owns no share, or whose cash is below the dealer's price, leaves the market,
and a new player takes its seat. The last line of the code block returns the dealer's price and its fill
limit ``\Lambda``:

```@example quickstart
dealer = build(MyDealerModel, (price = 100.0, depth = 5.0, number_of_traders = N,
    limit_per_trader = 10 / 225));
uniform = build(MyEntryMixModel, (colors = 5, bins = 9, maxstep = 1, lean = 0.0,
    conformity = 0.0, hold = 0.0, pricesensitive = 20 / 225));
market = build(MySocialMarketModel, (graph = graph, dealer = dealer, entrymix = uniform,
    colors = 5, bins = 9, maxstep = 1, news = 0.01, patience = 5, activity = 0.1,
    windows = (10.0, 40.0), bands = (1.0, 2.0), cash = 1000.0, holdings = 10,
    exitrule = ExitWhenEmpty(), rounding = RoundHalfTowardZero(), reading = ReadIntentions(),
    fill = FillAtAnyPrice(), seed = 1));
(dealerprice(market.dealer), market.dealer.limit)
```

## Run the market

The call `simulate(market, 1000)` runs steps 1 to 1,000 and returns the records of the run. The record
`run1.record` is a table with one row per step. The rows of steps 1, 250, 500, 750, and 1,000 show the
dealer's price after the fills, the Buy share and the Sell share of the social players, the number of
players who left in the step, and the column `meansignal`. The mean signal of a base rule is the mean of
its signals, one for each of the nine bins of this market. With the largest step ``D = 1`` of this
market, the mean signal runs from ``-1`` for a rule that signals Sell at every bin to ``1`` for a rule
that signals Buy at every bin, and the mean signal of a policy is the mean of the mean signals of its
base rules. The section [The base rule, the rule number, and the policy](@ref) defines the mean signal
and the three other traits of a base rule and of a policy. The column `meansignal` holds the mean, over
the social players, of the mean signal of their policies:

```@example quickstart
run1 = simulate(market, 1000);
run1.record[[1, 250, 500, 750, 1000], [:step, :price, :buyshare, :sellshare, :left, :meansignal]]
```

With uniform entry, the price stays near its starting value of 100, and the column `meansignal` stays
near 0, while players leave and new players take their seats. The column `left` counts the players who
left in each step, and its sum counts the players who left during the whole run:

```@example quickstart
sum(run1.record.left)
```

The leavers table `run1.leavers` holds one row for each player who left during the run: the step at which
the player left, its seat, its age, whether it was price-sensitive, the four traits of its policy (the
mean signal, the signal slope, the Hold share, and the resting signal), and the cash and the shares that
it took out of the market. The first five rows are:

```@example quickstart
first(run1.leavers, 5)
```

## Change the entry mix

The new entry mix gives every middle color the lean ``h_s = -1``, so the new players draw base rules
that favor Sell signals. The function `setentrymix!(market, sell)` puts the new entry mix `sell` in the
market, and the new entry mix needs the 5 colors, the nine bins, and the largest step ``D = 1`` of the
market. The players already in the seats keep their policies, and the second run continues from step
1,001, because the market keeps its step count:

```@example quickstart
sell = build(MyEntryMixModel, (colors = 5, bins = 9, maxstep = 1, lean = -1.0,
    conformity = 0.0, hold = 0.0, pricesensitive = 20 / 225));
setentrymix!(market, sell);
run2 = simulate(market, 1000);
run2.record[[1, 250, 500, 750, 1000], [:step, :price, :buyshare, :sellshare, :left, :meansignal]]
```

As players leave and new players with policies that favor Sell signals take their seats, the column
`meansignal` falls from near 0, and the dealer's price falls from its value after step 1,001, in the
first row of the table, to its value after step 2,000, in the last row.

## Read the records

The color counts `run2.colorcounts` hold one row per step and one column per color, from the Sell end
``-2`` to the Buy end ``2``. The last row counts the social players at each color during step 2,000:

```@example quickstart
run2.colorcounts[end, :]
```

Each run also returns its snapshots, copies of the state of every seat at the steps that the keyword
`snapshots` of `simulate(...)` chooses. Neither run in this example asked for a snapshot, so both lists
of snapshots are empty. To keep a run, the function `saverun(folder, run)` writes the record, the
leavers, the color counts, and the snapshots of the run into a folder, and the function
`loadrun(folder)` reads them back from that folder.
