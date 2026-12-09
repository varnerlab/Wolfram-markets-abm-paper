# SocialGraphMarkets: a market of traders on a social graph

This repository holds `SocialGraphMarkets`, a Julia package that simulates a stock market of traders on
a social graph. Each trader follows a set of other traders. A social player reads whether the traders it
follows intend to buy, hold, or sell, and its own policy turns what it reads into its own intention. A
price-sensitive player reads only the price. Orders for one share trade with each other, and a dealer
fills the orders that are left over and sets the price. In an open market, players leave under the exit
rule of the market, for example when they run out of shares or of cash, and a new player with a new
policy takes each empty seat. The studies and the manuscript of the paper that uses the package will be
added to this repository later.

## Install

The package needs Julia 1.12 or later. In a terminal, clone the repository, move into its folder, and
install the exact package versions recorded in `Manifest.toml`:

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
mix = build(MyEntryMixModel, (colors = 5, lean = 0.0, conformity = 0.0, hold = 0.0, pricesensitive = 20 / 225));
market = build(MySocialMarketModel, (graph = graph, dealer = build(MyDealerModel, (price = 100.0, depth = 5.0, number_of_traders = 4096, limit_per_trader = 10 / 225)), entrymix = mix, colors = 5, news = 0.01, patience = 5, activity = 0.1, windows = (10.0, 40.0), bands = (1.0, 2.0), cash = 1000.0, holdings = 10, exitrule = ExitWhenEmpty(), rounding = RoundHalfTowardZero(), seed = 1));
result = simulate(market, 1000);
```

The table `result.record` holds one row per step, with the dealer's price, the Buy share and the Sell share
of the social players, the order counts, and the number of players who left. The Quick start page of
the documentation explains each setting.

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
