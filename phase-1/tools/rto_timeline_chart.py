"""Draw an RTO/RPO timeline from the raw evidence CSVs.

Usage: python rto_timeline_chart.py <evidence-dir> <chart-config.json> <output.png>   (needs matplotlib)

The config holds what is specific to one run: title, time window, event markers,
shaded phases, RTO/RPO brackets and which order ids were lost. Example:
scenario-1.1/evidence/chart-config.json.
"""
import csv
import json
import sys
from datetime import datetime, timezone

import matplotlib

matplotlib.use("Agg")
import matplotlib.dates as md
import matplotlib.pyplot as plt

GOOD, BAD, LOST = "#0aac23", "#dc3c3d", "#f18a59"
INK, INK2, GRID, AXIS = "#191919", "#666666", "#e7e7e7", "#c2c2c2"


def ts(value):
    return datetime.fromisoformat(value.replace("Z", "+00:00"))


def at(day, hms):
    return datetime.fromisoformat(f"{day}T{hms}+00:00")


def main(evidence, config_file, out):
    cfg = json.load(open(config_file))
    day = cfg["date"]
    T = lambda hms: at(day, hms)  # noqa: E731
    lost_lo, lost_hi = cfg.get("lost_ids", [0, -1])

    syn = [(ts(r["timestamp_utc"]), r["ok"] == "True") for r in csv.DictReader(open(f"{evidence}/synthetic.csv"))]
    writes = []
    for r in csv.DictReader(open(f"{evidence}/writes.csv")):
        ok = r["ok"] == "True"
        lost = ok and r["id"] and lost_lo <= int(r["id"]) <= lost_hi
        writes.append((ts(r["client_ts_utc"]), "lost" if lost else ("ok" if ok else "fail")))

    plt.rcParams.update({"font.family": "DejaVu Sans", "font.size": 10, "text.color": INK,
                         "axes.labelcolor": INK2, "xtick.color": INK2, "ytick.color": INK2})
    fig, ax = plt.subplots(figsize=(13, 4.6), dpi=150)

    def strip(points, y, color, label):
        if points:
            ax.scatter(points, [y] * len(points), s=34, c=color, linewidths=0, label=label, zorder=3)

    strip([d for d, ok in syn if ok], 1.0, GOOD, "OK")
    strip([d for d, ok in syn if not ok], 1.0, BAD, "Failed")
    strip([d for d, s in writes if s == "ok"], 0.0, GOOD, None)
    strip([d for d, s in writes if s == "fail"], 0.0, BAD, None)
    strip([d for d, s in writes if s == "lost"], 0.0, LOST, "Accepted, then lost (not in the recovered DB)")

    for start, end, label in cfg.get("phases", []):
        ax.axvspan(T(start), T(end), color="#f2f2f2", zorder=0)
        mid = T(start) + (T(end) - T(start)) / 2
        ax.text(mid, 1.62, label, ha="center", va="bottom", fontsize=8.5, color=INK2)

    for hms, label, align in cfg.get("events", []):
        ax.axvline(T(hms), color=AXIS, lw=1, ls="--", zorder=1)
        ax.text(T(hms), 1.62, label, ha=align, va="bottom", fontsize=8.5, color=INK2)

    for start, end, row, label in cfg.get("brackets", []):
        y = 1.33 if row == "top" else -0.22
        ax.annotate("", xy=(T(start), y), xytext=(T(end), y),
                    arrowprops=dict(arrowstyle="<->", color=INK, lw=1.2))
        mid = T(start) + (T(end) - T(start)) / 2
        ax.text(mid, y + 0.07 if row == "top" else y - 0.07, label, ha="center",
                va="bottom" if row == "top" else "top", fontsize=10, fontweight="bold")

    for hms, y, label in cfg.get("notes", []):
        ax.text(T(hms), y, label, ha="center", va="center", fontsize=9, color=INK2)

    ax.set_yticks([0.0, 1.0], ["Write every 10 s\n(POST /api/items)", "Health check every 30 s\n(GET /ready)"])
    ax.set_ylim(-0.75, 2.0)
    ax.set_xlim(T(cfg["window"][0]), T(cfg["window"][1]))
    ax.xaxis.set_major_locator(md.MinuteLocator(byminute=cfg.get("tick_minutes", [0, 30])))
    ax.xaxis.set_major_formatter(md.DateFormatter("%H:%M", tz=timezone.utc))
    ax.set_xlabel(f"UTC, {day}")
    for side in ("top", "right", "left"):
        ax.spines[side].set_visible(False)
    ax.spines["bottom"].set_color(AXIS)
    ax.tick_params(axis="y", length=0)
    ax.grid(axis="x", color=GRID, lw=0.8, zorder=0)
    ax.set_axisbelow(True)

    fig.suptitle(cfg["title"], x=0.01, ha="left", fontsize=13, fontweight="bold")
    ax.legend(loc="upper left", bbox_to_anchor=(0.0, -0.2), ncol=3, frameon=False, fontsize=9, handletextpad=0.3)
    fig.text(0.99, 0.015, cfg.get("source", "Source: evidence/synthetic.csv, evidence/writes.csv. Simulated outage in a lab."),
             ha="right", fontsize=8, color=INK2)
    fig.tight_layout(rect=(0, 0.03, 1, 0.97))
    fig.savefig(out, facecolor="white")


if __name__ == "__main__":
    main(*sys.argv[1:4])
