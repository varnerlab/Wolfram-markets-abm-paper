# Outline: closed and open markets (draft, 2026-11-12)

## The story in four sentences

Selling intentions spread the same way in a closed market and in an open market.
What differs is whether traders can act on them. In the closed market, traders
run out of cash and shares, so the Sell majority is mostly orders that cannot be
filled, and the price falls about 25% and then stops moving. In the open market,
new players bring cash and shares, the market without a rule switch is a bull
market, and the price fall grows with the number of sellers.

## Why most of the manuscript survives

With technical traders held, no decision depends on cash, shares, or price. A
new player keeps the intention and the rule of its seat. The Buy, Hold, and Sell
history of an open market is then identical, step for step, to the closed
market's history. Checked on 12 runs (3 starting markets, 2 fractions, switched
and control): every Sell and Buy fraction and every final grid matched, while
the prices differed.

Every held-trader result about intentions is therefore already an open-market
result, with no new runs.

## Results, in order

| # | Section | Source | New runs |
|---|---|---|---|
| 1 | A rule switch gives a Sell majority. One-time instruction. Screen of 18 rules. | Current Results 1, Fig. 1, three tables. Unchanged. | None |
| 2 | No decision needs the price. The crossover. | Current Results 2, Fig. 2A–B. Unchanged. | None |
| 3 | Market size and observation time. | Current Fig. 3 and its section. Unchanged. | None |
| 4 | How often traders update. | Current Results 4 and its table. Unchanged. It now also explains the overnight clock in section 9. | None |
| 5 | **The closed market runs out of resources.** Share of traders with no shares or too little cash, filled orders per step, flat price with two buyers per seller. | New text. Current Fig. 6 (cash and share multipliers) and the inventory-information study move here as closed-market evidence. | Small: record resources in the archived closed runs |
| 6 | **The open market.** Same intentions, different prices and trades. Bull-market control, price fall grows with the fraction. | New centerpiece figure, closed beside open. | Yes, 50 starting markets |
| 7 | Dealer depth sets the size of the fall. | Current Results 6, Fig. 2C–D, Fig. 5. Same text, open-market numbers beside the closed ones. | Yes |
| 8 | **Who enters.** New players bring any rule. The rule switch as a change in the entry mix. The price peaks before the majority. | New figure from the entry-mix pilots. | Yes |
| 9 | **Trading hours.** Intentions turn overnight, and the price opens lower. | New figure from the trading-hours pilots. | Yes |

Sections 1–4 keep their figures and numbers. Sections 5–9 are new or get new
numbers.

## What moves to the supplement, unchanged

- Longer runs and the five example markets (current Fig. 4 and its table).
- Transaction fees.
- Following shared advice and copying.
- All current supplementary tables and both supplementary figures.

- Technical traders inside the grid (the current table), with open-market
  rows added. This is an option of the model and is off by default. With these
  traders active, closed and open markets no longer share their intentions, so
  the open-market rows need new runs.

Each is labeled as a closed-market result.

## Other sections

- **Abstract and title.** Rewrite. Keep "When Selling Spreads".
- **Introduction.** Keep paragraphs 1–3. Rewrite the last paragraph (the study
  design) around closed and open markets.
- **Methods.** Keep all seven subsections. Add dealer noise to the trading
  subsection. Add one subsection, "Open market": turnover, the entry mix, and
  trading hours. Add the arrivals to the appendix's conservation section.
- **Discussion.** Keep the paragraphs on the rule switch, price feedback, dealer
  reserves, and the comparison with established models. Add one paragraph on
  closed and open markets. Shorten the paragraphs on inventory information and
  following. Update the limitations.
- **Schematics.** Keep Fig. 1 (rule number, lookup tables, paired grids). Add
  the lecture's market schematic, extended with players entering and leaving.

## Choices made so far

- Dealer noise is part of the open market. The archived closed runs stay
  without noise, and one supplementary check shows that noise does not change
  the closed-market results.
- The trading day is `PAPER_TRADING_HOURS` in `code/src/OpenMarket.jl`.
- New studies use 50 starting markets, as in the manuscript. The pilots used 20.

## Open questions

- Following shared advice: supplement of this paper, or a separate paper?
- Sources for the Introduction on players and money entering and leaving real
  markets. None are in the reference list yet.
- Source for the overnight share of daily price variance.
