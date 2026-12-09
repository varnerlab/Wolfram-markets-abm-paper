"""Summarize the open-market pilot: one row per arm and technical-trader setting.

Usage: python3 code/open-market/Summarize.py output/rebuilt/open-market-v1-pilot
"""
import csv, statistics as st, sys
from collections import defaultdict
from pathlib import Path

study = Path(sys.argv[1])
rows = list(csv.DictReader(open(study / "Run-Summary.csv")))
groups = defaultdict(dict)
order = []
for r in rows:
    key = (r["arm"], r["boundary"])
    if key not in groups:
        order.append(key)
    groups[key].setdefault(r["role"], {})[r["seed"]] = r

def med(values):
    return st.median(values)

fields = ["arm", "technical", "markets", "majority_switch", "majority_control",
          "sell_late_switch", "sell_late_control", "drawdown_switch", "drawdown_control",
          "drawdown_effect", "price_ratio_switch", "price_ratio_control",
          "filled_before", "filled_late_switch", "filled_late_control",
          "no_shares_late_switch", "move_late_switch", "move_before"]
out = []
for arm, boundary in order:
    s, c = groups[(arm, boundary)]["switch"], groups[(arm, boundary)]["control"]
    seeds = sorted(s)
    f = lambda d, k: [float(d[x][k]) for x in seeds]
    out.append(dict(
        arm=arm, technical="held" if boundary == "hold" else "active", markets=len(seeds),
        majority_switch=sum(s[x]["majority"] == "true" for x in seeds),
        majority_control=sum(c[x]["majority"] == "true" for x in seeds),
        sell_late_switch=med(f(s, "sell_late")), sell_late_control=med(f(c, "sell_late")),
        drawdown_switch=med(f(s, "max_drawdown")), drawdown_control=med(f(c, "max_drawdown")),
        drawdown_effect=med([a - b for a, b in zip(f(s, "max_drawdown"), f(c, "max_drawdown"))]),
        price_ratio_switch=med(f(s, "price_ratio")), price_ratio_control=med(f(c, "price_ratio")),
        filled_before=med(f(s, "filled_before")),
        filled_late_switch=med(f(s, "filled_late")), filled_late_control=med(f(c, "filled_late")),
        no_shares_late_switch=med(f(s, "no_shares_late")),
        move_late_switch=med(f(s, "log_return_sd_late")), move_before=med(f(s, "log_return_sd_before"))))
with open(study / "Arm-Summary.csv", "w", newline="") as handle:
    writer = csv.DictWriter(handle, fieldnames=fields)
    writer.writeheader()
    writer.writerows(out)

print(f"{'arm':36s} {'tech':6s} {'maj s/c':>8s} {'sell s':>6s} {'sell c':>6s} {'dd s':>6s} {'dd c':>6s} "
      f"{'P s':>6s} {'P c':>6s} {'fill0':>6s} {'fill s':>6s} {'fill c':>6s} {'noshr':>6s}")
for r in out:
    print(f"{r['arm']:36s} {r['technical']:6s} {r['majority_switch']:>3d}/{r['majority_control']:<3d}  "
          f"{r['sell_late_switch']:6.2f} {r['sell_late_control']:6.2f} {r['drawdown_switch']:6.2f} "
          f"{r['drawdown_control']:6.2f} {r['price_ratio_switch']:6.2f} {r['price_ratio_control']:6.2f} "
          f"{r['filled_before']:6.0f} {r['filled_late_switch']:6.0f} {r['filled_late_control']:6.0f} "
          f"{r['no_shares_late_switch']:6.2f}")
