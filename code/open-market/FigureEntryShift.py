"""Pilot figure: the rule switch as a change in who enters (0.1% turnover).

Usage: python3 code/open-market/FigureEntryShift.py output/rebuilt/open-market-v1-pilot
"""
import statistics as st, sys
from collections import defaultdict
from pathlib import Path
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

study = Path(sys.argv[1])
REFRESH, BOUNDARY, BLOCK = "0.001", "hold", 20
SHARES = ["0.15", "0.25", "0.5", "1.0"]
BLUES = dict(zip(SHARES, ["#86b6ef", "#3987e5", "#1c5cab", "#0d366b"]))
INK, MUTED, GRID, AXIS, SURFACE = "#0b0b0b", "#898781", "#e1e0d9", "#c3c2b7", "#fcfcfb"

def medians(name):
    series = defaultdict(list)
    for line in open(study / f"Entry-Shift-Trajectory-{name}.csv"):
        key, *values = line.strip().split(",")
        refresh, boundary, seed, share = key.split("|")
        if refresh == REFRESH and boundary == BOUNDARY:
            series[share].append([float(v) for v in values])
    return {share: [st.median(col) for col in zip(*runs)] for share, runs in series.items()}

price, sell, control = medians("price"), medians("sell"), medians("control_price")
steps = [BLOCK*(i + 0.5) for i in range(len(price["1.0"]))]

plt.rcParams.update({"font.size": 10, "font.family": "DejaVu Sans", "axes.edgecolor": AXIS,
                     "axes.labelcolor": INK, "xtick.color": MUTED, "ytick.color": MUTED})
fig, axes = plt.subplots(1, 2, figsize=(11, 4.3), facecolor=SURFACE)
for ax in axes:
    ax.set_facecolor(SURFACE)
    ax.grid(axis="y", color=GRID, linewidth=0.8)
    ax.set_axisbelow(True)
    for side in ("top", "right"):
        ax.spines[side].set_visible(False)
    ax.set_xlabel("Steps after the entry mix changes")
    ax.set_xlim(0, 3000)

ax = axes[0]
ax.plot(steps, control["1.0"], color=MUTED, linewidth=2, linestyle=(0, (4, 3)), label="No change")
for share in SHARES:
    ax.plot(steps, price[share], color=BLUES[share], linewidth=2,
            label=f"{float(share):.0%} bring Rule 19286")
ax.axhline(1.0, color=AXIS, linewidth=0.8)
ax.set_ylabel("Price / price at the change")
ax.set_title("Share price", loc="left", color=INK, fontsize=11)
ax.set_ylim(0.4, 1.4)

ax = axes[1]
for share in SHARES:
    ax.plot(steps, sell[share], color=BLUES[share], linewidth=2)
ax.axhline(0.5, color=AXIS, linewidth=0.8)
ax.text(1300, 0.515, "Sell majority", color=MUTED, fontsize=9, ha="left")
labels = {"1.0": (640, 0.72), "0.5": (1060, 0.62), "0.25": (2560, 0.57), "0.15": (2560, 0.30)}
for share, (x, y) in labels.items():
    ax.text(x, y, f"{float(share):.0%}", color=INK, fontsize=9)
ax.set_ylabel("Fraction who intend to sell")
ax.set_title("Sell intentions", loc="left", color=INK, fontsize=11)
ax.set_ylim(0, 1)

fig.legend(*axes[0].get_legend_handles_labels(), loc="lower center", ncol=5, frameon=False, fontsize=9, title="New players after the change", title_fontsize=9,
           labelcolor=INK, handlelength=2.2, columnspacing=1.4)
fig.suptitle("A change in who enters: 0.1% turnover per step, technical traders held, median of 20 markets",
             x=0.01, ha="left", fontsize=11, color=INK)
fig.tight_layout(rect=(0, 0.11, 1, 0.95))
fig.savefig(study / "Entry-Shift-Pilot.png", dpi=170, facecolor=SURFACE)
print(study / "Entry-Shift-Pilot.png")
