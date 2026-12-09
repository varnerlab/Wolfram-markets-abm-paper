"""Pilot figure: three ways for intentions to update while the exchange is closed.

Usage: /opt/homebrew/bin/python3 code/open-market/FigureAttention.py output/rebuilt/open-market-v1-pilot
"""
import statistics as st, sys
from collections import defaultdict
from pathlib import Path
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

study = Path(sys.argv[1])
BOUNDARY, SHARE, BLOCK, DAY, REGULAR = "hold", "1.0", 30, 1440, 390
ARMS = [("1.0", "1"), ("1.0", "10"), ("0.1", "1")]                   # (attention, every)
NAMES = {("1.0", "1"): "All traders, every minute", ("1.0", "10"): "All traders, every 10th minute",
         ("0.1", "1"): "Each trader, 10% chance per minute"}
COLORS = dict(zip(ARMS, ["#2a78d6", "#eb6834", "#1baf7a"]))
INK, MUTED, GRID, AXIS, SURFACE, SHADE = "#0b0b0b", "#898781", "#e1e0d9", "#c3c2b7", "#fcfcfb", "#f0efec"

def medians(name):
    series = defaultdict(list)
    for line in open(study / f"Attention-Trajectory-{name}.csv"):
        key, *values = line.strip().split(",")
        attention, every, boundary, seed, share = key.split("|")
        if boundary == BOUNDARY and share == SHARE:
            series[(attention, every)].append([float(v) for v in values])
    return {k: [st.median(col) for col in zip(*runs)] for k, runs in series.items()}

price, sell = medians("price"), medians("sell")
days = [1 + BLOCK*(i + 0.5)/DAY for i in range(len(price[ARMS[0]]))]      # day 1 starts at 1.0

plt.rcParams.update({"font.size": 10, "font.family": "DejaVu Sans", "axes.edgecolor": AXIS,
                     "axes.labelcolor": INK, "xtick.color": MUTED, "ytick.color": MUTED})
fig, axes = plt.subplots(1, 2, figsize=(11, 4.4), facecolor=SURFACE)
for ax in axes:
    ax.set_facecolor(SURFACE)
    for day in range(1, 8):
        ax.axvspan(day + REGULAR/DAY, day + 1, color=SHADE, linewidth=0)
    ax.grid(axis="y", color=GRID, linewidth=0.8)
    ax.set_axisbelow(True)
    for side in ("top", "right"):
        ax.spines[side].set_visible(False)
    ax.set_xlim(1.75, 4.5)
    ax.set_xticks([2, 3, 4])
    ax.set_xticklabels(["Open, day 2", "Open, day 3", "Open, day 4"])

ax = axes[0]
for arm in ARMS:
    ax.plot(days, price[arm], color=COLORS[arm], linewidth=2, label=NAMES[arm])
ax.set_ylabel("Price / price at the open of day 2")
ax.set_title("Share price", loc="left", color=INK, fontsize=11)
ax.set_ylim(0.3, 1.05)
ax.text(2.64, 1.005, "exchange closed", color=MUTED, fontsize=9, ha="center")

ax = axes[1]
for arm in ARMS:
    ax.plot(days, sell[arm], color=COLORS[arm], linewidth=2)
ax.axhline(0.5, color=AXIS, linewidth=0.8)
ax.text(1.78, 0.515, "Sell majority", color=MUTED, fontsize=9, ha="left")
ax.set_ylabel("Fraction who intend to sell")
ax.set_title("Sell intentions", loc="left", color=INK, fontsize=11)
ax.set_ylim(0, 1)

fig.legend(*axes[0].get_legend_handles_labels(), loc="lower center", ncol=3, frameon=False, fontsize=9,
           labelcolor=INK, handlelength=2.2, columnspacing=1.6,
           title="Who updates an intention while the exchange is closed", title_fontsize=9)
fig.suptitle("From the open of day 2, every new player brings Rule 19286 (0.1% turnover, median of 20 markets)",
             x=0.01, ha="left", fontsize=11, color=INK)
fig.tight_layout(rect=(0, 0.11, 1, 0.95))
fig.savefig(study / "Attention-Pilot.png", dpi=170, facecolor=SURFACE)
print(study / "Attention-Pilot.png")
