# SocialGraphMarkets: a market of traders on a social graph

[![Tests](https://github.com/varnerlab/Wolfram-markets-abm-paper/actions/workflows/Tests.yml/badge.svg?branch=main)](https://github.com/varnerlab/Wolfram-markets-abm-paper/actions/workflows/Tests.yml?query=branch%3Amain)
[![Documentation](https://img.shields.io/badge/docs-dev-blue.svg)](https://varnerlab.github.io/Wolfram-markets-abm-paper/dev/)

This repository holds `SocialGraphMarkets`, a Julia package that simulates a stock market of traders on a
social graph. Each trader follows a set of other traders and is either a social player or a
price-sensitive player. A social player has a color on a ladder of colors from a Sell end to a Buy end,
and intends to buy at the Buy end, to sell at the Sell end, and to hold at every other color. In each
step, a social player reads the traders it follows, their intentions to buy, hold, or sell, or their
colors, as a setting of the market chooses, and sorts the sum of what it reads into one of a fixed number
of bins. Its own policy, a set of base rules, each of which maps a bin to a signal to buy, hold, or sell,
then moves its color up or down the ladder by at most the largest step, a number of colors that a setting
of the market chooses. A price-sensitive player reads only the price. The intentions that the players can
back with cash or a share become orders for one share. The fill rule of the market says when an order can
trade: at any price, only inside the limit price of the order, or with a fixed chance in each step.
The dealer considers orders in the order traders submitted them, across buys and sells. Each completed
trade is between a trader and the dealer. Each trade preserves the product of the dealer's
cash and shares. In an open market, players leave under the exit rule of the market, for example when a
player owns no share or its cash is below the dealer's price. A new player then takes the place of each
player who leaves, with a policy drawn from the entry mix, the distribution from which every new player
draws its policy. The repository also holds the paper that uses the package, with its simulation data
and the scripts that draw its figures.

## Install

The package needs Julia 1.12 or later. A run repeats exactly on the version of Julia recorded in
`Manifest.toml`, Julia 1.12.7, because another version of Julia can draw different random numbers from
the same seed. In a terminal, clone the repository, move into its folder, and install the exact package
versions recorded in `Manifest.toml`:

```sh
git clone https://github.com/varnerlab/Wolfram-markets-abm-paper.git
cd Wolfram-markets-abm-paper
julia --project=. --startup-file=no -e 'using Pkg; Pkg.instantiate()'
```

To run the tests, run `julia --project=. --startup-file=no -e 'using Pkg; Pkg.test()'` in the
repository folder.

## Quick start

Start Julia in the repository folder with `julia --project=. --startup-file=no`, and run the five lines
of the quick start, which build an open market of 64 × 64 traders and run it for 1,000 steps:

```julia
using SocialGraphMarkets
graph = build(MySocialGraphModel, (kind = PreferentialSocialGraph(), number_of_traders = 4096, mean_followed = 4, attention = (0.5, 1.0), rewire = 0.1, seed = 1));
mix = build(MyEntryMixModel, (colors = 5, bins = 9, maxstep = 1, lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 20 / 225));
market = build(MySocialMarketModel, (graph = graph, dealer = build(MyDealerModel, (price = 100.0, depth = 5.0, number_of_traders = 4096, limit_per_trader = 10 / 225)), entrymix = mix, colors = 5, bins = 9, maxstep = 1, news = 0.01, patience = 5, activity = 0.1, windows = (10.0, 40.0), bands = (1.0, 2.0), cash = 1000.0, holdings = 10, exitrule = ExitWhenEmpty(), rounding = RoundHalfTowardZero(), reading = ReadIntentions(), fill = FillAtAnyPrice(), seed = 1));
result = simulate(market, 1000);
```

The market of the quick start has 5 colors, nine bins, and the largest step 1, its social players read
the intentions of the traders they follow, and every order can trade at any price. With the largest step
`maxstep = 1`, a base rule moves a social player one color at most in a step, as the section
[The base rule, the rule number, and the policy](https://varnerlab.github.io/Wolfram-markets-abm-paper/dev/model/#The-base-rule,-the-rule-number,-and-the-policy)
of the model page explains. The nine bins, the largest step 1, the reading of intentions, and the fill
rule `FillAtAnyPrice()` are those of the market of the CHEME 5800 L16a lecture. The table
`result.record` holds one row per step, with the dealer's price, the Buy share and the Sell share of the
social players, the order counts, and the number of players who left. The section "Settings and their
names in the code" of the model page of the documentation explains each setting.

## The paper

The paper, "How investor decisions shape the depth and duration of price declines", is in the folder
`paper-arxiv/`. The file `paper-arxiv/market-recovery.pdf` is the compiled paper, and
`paper-arxiv/main.tex` is its LaTeX source. The paper simulates two exchanges, each with its own dealer.
The file `studies/src/Routing.jl` adds the second dealer and the broker that sends each order to the
dealer with the best price.

The simulation data are in the folder `studies/figures/results/policy-timing/julia-1.13.5/`. The scripts
that analyze the simulation data, draw Figures 1 through 5 and Supplementary Figure S1, and write Tables
3 and 5 are in the folder `studies/figures/paper/`. The simulations and the analysis used Julia 1.13.5,
and the figures also need pdfLaTeX. To repeat the analysis and redraw the figures from the simulation
data, run these two commands in the repository folder:

```sh
julia --project=studies --startup-file=no -e 'using Pkg; Pkg.instantiate()'
julia --project=studies --startup-file=no studies/figures/paper/run-all.jl
```

The `run-all.jl` script writes its tables and figures to the folder `studies/figures/results/paper-julia/`.
The file `studies/figures/results/policy-timing/julia-1.13.5/REPRODUCE.txt` describes the columns of the
simulation data and gives the commands that run the simulations again. The one-minute prices of SPY, an
exchange-traded fund that tracks the S&P 500 index, are not part of the repository. The `REPRODUCE.txt`
file says how to obtain the SPY prices.

## The studies

The folder `studies/` holds the study code of the paper, in its own Julia project. Every study starts
from the baseline settings, which are the settings of the quick start with 256 × 256 traders in place of
64 × 64, and changes some of those settings. The file `studies/src/Settings.jl` holds the baseline
settings and the functions that build a market from a table of settings. The file `studies/src/Runs.jl`
holds the runner, which runs many markets on several threads and saves each run with its settings, its
seeds, and the commit of the code. The file `studies/src/Measures.jl` holds the measures that the
studies read from the price of a run, such as the volatility, the standard deviation of the growth rates
of the price, where the growth rate of a step is the change in the logarithm of the price over the step.
To install the packages of the studies and run the tests of the study code, run these two commands in
the repository folder:

```sh
julia --project=studies --startup-file=no -e 'using Pkg; Pkg.instantiate()'
julia -t 4 --project=studies --startup-file=no studies/test/runtests.jl
```

A pilot is a study that runs before the main studies of the paper and tests whether a planned figure
can carry its claim. The folder `studies/pilots/` holds the scripts of the four pilots and the script
`spy-statistics.jl`, which computes the statistics of the one-minute growth rates of SPY, an
exchange-traded fund that tracks the S&P 500 index, from a file of one-minute prices that is not part
of the repository. The header of each script says what the script tests or computes and gives the full
command that runs the script. The folder `studies/pilots/results/` holds the tables that the scripts
write, and each pilot script saves its runs and its plots in the folder `studies/pilots/output/`, which
is not part of the repository. A pilot script runs from the repository folder on at most 10 threads. A
second start of the same command skips the runs that finished and starts the other runs again from
their first step. The command that runs pilot 1 is:

```sh
julia -t 10 --project=studies --startup-file=no studies/pilots/pilot1-social-effect.jl
```

## Documentation

The documentation is at <https://varnerlab.github.io/Wolfram-markets-abm-paper/>. The site states the
model with its equations, works through an example on a 64 × 64 market, and holds the docstring of every
type and function. To build
the documentation on your own computer, run the `docs/make.jl` build command in the repository folder,
and then open `docs/build/index.html` in a browser:

```sh
julia --project=docs --startup-file=no -e 'using Pkg; Pkg.instantiate(); include("docs/make.jl")'
```

## The earlier grid-market paper

The earlier grid-market paper, with its code and its outputs, is at the tag `grid-market-v1` of this
repository. The folder `meng-project/` belongs to the earlier grid-market paper.

## License

The code is released under the MIT License, in the file `LICENSE`.
