# Open market: turnover, the entry mix, and trading hours

Exploratory code for an open market. The first three mechanisms were first used
in the CHEME 5660 lecture on Wolfram markets. None of these results are in the
manuscript.

- **Turnover.** At each step, each interior trader leaves with probability
  `refresh_rate`. A new player takes the seat with the starting cash and shares
  and keeps the seat's intention.
- **Contrarian players.** A fraction `contrarian_fraction` of the traders, and
  of the new players, follow `contrarian_rule` (default Rule 377) in place of
  the rule of their seat.
- **Fresh players.** Once, a fraction `fresh_fraction` of the traders is
  replaced by players with the starting cash and shares who follow `fresh_rule`.
- **Entry mix.** A new player draws its rule from `entry`, a probability
  distribution over the 19,683 rules, in place of taking the rule of its seat.
  A rule switch is then a change in the entry mix at `entry_step`.
- **Dealer noise.** The dealer's cash is multiplied by a lognormal factor at
  each step (`noise_volatility`, `step_length`).
- **Trading hours.** A day is `regular_steps` steps of regular hours followed by
  `closed_steps` steps with the exchange closed. While the exchange is closed,
  `closed_activity` scales the orders that reach the dealer and the arrival of
  new players, and `closed_noise` scales the variance of the dealer noise.
  Intentions slow down in one of two ways. With `closed_update_every = k`, all
  traders update together on every k-th closed step. With `closed_attention`,
  each trader updates with that probability at each closed step.
  `PAPER_TRADING_HOURS` holds the settings chosen for the paper: 5% of orders,
  10% of the noise variance, and all traders updating on every 10th closed step.

- **Technical traders inside the grid** (off by default). A fraction
  `interior_technical_fraction` of the interior traders follows the band rule of
  the technical traders along the edge. A new player in such a seat is again a
  technical trader.

The mechanisms are one observer, `MyOpenMarketObserver`, on the simulator in
`code/src`:

| File | Contents |
|---|---|
| `code/src/Types.jl` | The types `MyEntryMix` and `MyOpenMarketObserver`. |
| `code/src/Factory.jl` | `build(MyEntryMix, ...)`, `build(MyOpenMarketObserver, ...)`, and `build_open_market_configuration`. |
| `code/src/OpenMarket.jl` | What the observer does at each step, `PAPER_TRADING_HOURS`, and `checked_open_run`. |
| `Include.jl` | Loads the packages and the source files. Every script in this folder starts with it. |
| `Support.jl` | Functions that the pilots share: block means, daily summaries, and output files. |

The simulator has two changes for this study, and its defaults and results are
unchanged. An observer can declare that it supports technical traders inside
the grid, and an observer can decide which orders reach the dealer.

New players bring cash and shares into the market, so
`checked_open_run(config, settings; pre = ...)` checks conservation after
subtracting what they bring. `settings` is a named tuple of the observer's
settings, for example `(refresh_rate = 0.001, noise_volatility = 0.4)`.

```sh
julia --project=code --startup-file=no code/open-market/Test.jl
julia -t 12 --project=code --startup-file=no code/open-market/Pilot.jl output/rebuilt/open-market-v1-pilot
python3 code/open-market/Summarize.py output/rebuilt/open-market-v1-pilot
```

`Test.jl` checks that a run with every mechanism off equals the run with no
observer, and that closed runs reproduce the archived price, Sell-fraction, and
final-grid hashes of the inventory-visibility study. The random streams use the
lecture's seed offsets, and the same settings reproduce the lecture's
`run_viewport_rule_switch` and `run_noisy_rule_switch` runs exactly.

`Pilot.jl` runs 2,200 simulations on twenty starting markets (seeds
740001-740020) that no other study uses. It is a pilot: the arms were chosen
after looking at lecture runs, and no outcome was fixed in advance.

The later pilots use the same twenty starting markets. Each script names its
settings at the top and writes to the same output folder.

| Script | Question | Runs |
|---|---|---|
| `PilotBaseModel.jl` | Do the two main comparisons hold in closed, closed with noise, and open markets? | 2,880 |
| `PilotEntryMix.jl` | What does a market look like when new players bring different rules? | 1,040 |
| `PilotEntryShift.jl` | What happens when the entry mix shifts toward Rule 19286? | 720 |
| `PilotTradingHours.jl` | How much after-hours trading does an opening gap need? | 480 |
| `PilotAttention.jl` | How should intentions update while the exchange is closed? | 840 |
| `PilotInteriorTechnical.jl` | What do technical traders inside the grid change, in closed and open markets? | 1,680 |

The figure scripts (`FigureEntryShift.py`, `FigureTradingHours.py`,
`FigureAttention.py`) need matplotlib and take the output folder as their argument.
