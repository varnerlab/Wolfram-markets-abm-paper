# What is a market microstate?

A market microstate specifies who occupies each network position, what each investor can do next and which orders and dealer resources are available for trading. We can test a proposed description by pausing the market and asking whether it determines the next decisions, trades and price for given random inputs.

## The state at the end of a second

Take the instant after settlement, replacement and scheduling the next reversal. Hold the two networks, listening seats and market rules fixed. For these simulations a sufficient economic description includes the following information.

| Component | Information carried forward | Why it matters |
|---|---|---|
| Occupant of each labeled seat | Current intention, policy, cash, shares and whether the investor follows or opposes news, or still awaits that assignment | A listening seat gives access to its neighbors’ intentions. Other seats use signal zero. The policy maps the observed signal and current intention to a step. Resources limit orders and determine exits. |
| Trading status | Outstanding orders with owner, side, limit, age and priority, plus any scheduled reversal | Two investors displaying the same buy intention can be waiting for a fill or due to reverse. |
| Each dealer | Cash and shares posted for trading and held in reserve | A one-share order changes the quote by an amount that depends on the posted pool. |
| External inputs and reporting | Time, news process or supplied news sequence, and last transaction price | The last trade carries forward through seconds without a trade. |

An exact computer restart also retains the random streams, update buffers and counters. A stochastic model can instead specify how to draw the next inputs, including attention, order priority and dealer shocks. To model news jointly with the market, include the state that generates the next headline. The restart test checks sufficiency. It leaves open which details we could drop.

The original fraction of investors in each intention state remains a useful **macrostate**. It is a summary of a much larger set of microscopic configurations. At a given instant we can preserve even the intention displayed at every seat and still change the next order count.

## Four market snapshots

I used the first listed qualified market at 8,192 investors for each network. Each replay reproduced all 26 original minute columns over six sessions. I saved the market after the first measured minute, at second 57,460. The untouched restarts reproduced the next minute’s growth rate and trading counts.

I moved eligible investors between listening seats on the same exchange, grouping them by displayed intention and interpretation of news. Each investor kept their policy, cash and shares. Investors with pending orders, endpoint intentions, scheduled resets or a new entry at the checkpoint stayed in place. In the rotation, each eligible investor moved one place along the list of seats in their group, wrapping around at the end. The graph, displayed intentions, dealer pools and next attention and news draws by seat stayed fixed. This changes which investor encounters which local signal.

| Network | Original new orders | One rotation | Mean over all eligible assignments | Same inputs for each investor |
|---|---:|---:|---:|---:|
| Grid | 7 | 46 | 46.6 | 7 |
| Preferential attachment | 9 | 48 | 55.4 | 9 |
| Random | 8 | 59 | 67.6 | 8 |
| Small-world | 135 | 160 | 172.5 | 135 |

All columns count new orders in the **next second** across both exchanges. They exclude older orders that executed in that second. For the exact mean, each eligible investor has equal probability of occupying each seat in their group. I averaged the submission indicator over those destinations for each investor and added the unchanged orders. This calculation conditions on the realized next signals, direct news moves and opening quotes. The last column further restricts moves to seats with identical next inputs. Its agreement follows from the fixed policies and checks the calculation.

I also kept every investor in place and transferred roughly half of each dealer’s posted shares and matching cash into reserve. Each dealer retained its total assets and the same ratio of posted cash to posted shares. The next decisions and new order counts stayed unchanged in all four cases. The opening quotes and subsequent one-minute growth rates changed in all four. In the small-world example, both runs submitted 135 new orders. Executions in the first second fell from 135 to 95.

## What the Boltzmann model describes

For an initial policy, alignment A sums the prescribed step times half the signed neighbor signal over the 15 instructions. With social preference J, the initial draw has probability proportional to exp(JA). Summing −JA over the investors gives a policy energy that is invariant to these rearrangements. The empirical entropy of the policy frequencies is also invariant. Neither quantity records the pairing of an investor with a local signal. News can bias replacement policies. The initial draw law alone does not establish an equilibrium distribution for the evolving market.

The open question is whether trading creates persistent associations between investors and the inputs they encounter. One candidate measurement is the mean number of new orders under uniform reassignment minus the actual number. A positive gap means fewer orders than expected from mixing those same investors. Since this calculation uses next-second inputs, it is a retrospective diagnostic. To test prediction, average over possible future inputs or use only completed observations before the forecast begins.

These four selected snapshots establish a distinction between states. They cannot establish how often the gap occurs or whether it explains volatility clustering. A next test would measure the gap over time in the 2,048 baseline runs, including those that failed the SPY screen, and ask whether it predicts subsequent absolute one-minute growth rates after accounting for public news and dealer liquidity.

## Reproduction

The [paired records](checks/microstate/comparisons.csv) contain the three restarts per market. The [assignment calculations](checks/microstate/mixing.csv) contain the conditional means and the control that preserves the inputs. After [setup](../README.md), run the following command in the market atlas folder.

```sh
julia --startup-file=no run.jl microstate
```

The launcher compares both new tables with the archived records byte for byte. The 400-market collection stays unchanged.
