# SocialGraphMarkets.jl

SocialGraphMarkets is a Julia package that simulates a stock market of traders on a social graph. Each
trader follows a set of other traders and is either a social player or a price-sensitive player. A social
player has a color on a ladder of colors from a Sell end to a Buy end, and intends to buy at the Buy end,
to sell at the Sell end, and to hold at every other color. In each step, a social player reads the
traders it follows, their intentions to buy, hold, or sell, or their colors, as a setting of the market
chooses, and sorts the sum of what it reads into one of a fixed number of bins. Its own policy, a set of
base rules, each of which maps a bin to a signal to buy, hold, or sell, then moves its color up or down
the ladder by at most the largest step, a number of colors that a setting of the market chooses. A
price-sensitive player reads only the price. The intentions that the players can back with cash or a
share become orders for one share. The fill rule of the market says when an order can trade: at any
price, only inside the limit price of the order, or with a fixed chance in each step. The orders that can
trade under the fill rule of the market are matched with each other, and a dealer that keeps the product
of its cash and its shares fixed fills the orders that are left over and can trade, and sets the price.
In an open market, players leave under the exit rule of the market, for example when a player owns no
share or its cash is below the dealer's price. A new player then takes the place of each player who
leaves, with a policy drawn from the entry mix, the distribution from which every new player draws its
policy. The page [The model](model.md) states each rule of the market with its equations.

The repository [varnerlab/Wolfram-markets-abm-paper](https://github.com/varnerlab/Wolfram-markets-abm-paper)
holds the package and the studies of the paper that uses the package, and the repository will also hold
the manuscript of the paper. The code of the studies is in the folder `studies/` of the repository, in
its own Julia project, and the section "The studies" of the file `README.md` of the repository describes
that folder.

## Install

The package is not in the General registry of Julia packages, and it needs Julia 1.12 or later. To add
the package to your own project, run the `Pkg.add(...)` command in a terminal, in the folder of that
project:

```sh
julia --project=. --startup-file=no -e 'using Pkg; Pkg.add(url = "https://github.com/varnerlab/Wolfram-markets-abm-paper")'
```

The repository records the exact versions of the packages that it uses, and the version of Julia,
1.12.7, in its `Manifest.toml`. A run repeats exactly with the recorded versions of the packages and of
Julia, and another version of Julia can draw different random numbers from the same seed. To use the
recorded package versions, clone the repository and install them, in a terminal:

```sh
git clone https://github.com/varnerlab/Wolfram-markets-abm-paper.git
cd Wolfram-markets-abm-paper
julia --project=. --startup-file=no -e 'using Pkg; Pkg.instantiate()'
```

To run the tests, run `julia --project=. --startup-file=no -e 'using Pkg; Pkg.test()'` in the same
folder.

## Pages

- [The model](model.md) states the rules of the market, with their equations and the names of their
  settings in the code.
- [Quick start](quickstart.md) builds an open market of 64 × 64 traders, runs it, changes the entry
  mix, runs it again, and reads the records.
- [Library](library.md) holds the docstring of every exported type and function, grouped by source
  file.
- [Internals](internals.md) holds the docstrings of the private functions.
