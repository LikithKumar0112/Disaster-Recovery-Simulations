"""Draw the SIM-1.1 RTO/RPO timeline from the raw evidence CSVs.

Usage: python rto_timeline_chart.py <evidence-dir> <output.png>   (needs matplotlib)
Event times below are the SIM-1.1 markers from incident-log.md; change them for another run.
"""
import csv, sys
from datetime import datetime, timezone
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import matplotlib.dates as md

E = sys.argv[1]; OUT = sys.argv[2]
def t(s): return datetime.fromisoformat(s.replace("Z", "+00:00"))
def T(hms): return datetime.fromisoformat(f"2026-12-16T{hms}+00:00")

syn = [(t(r["timestamp_utc"]), r["ok"] == "True") for r in csv.DictReader(open(f"{E}/synthetic.csv"))]
wr = []
for r in csv.DictReader(open(f"{E}/writes.csv")):
    ok = r["ok"] == "True"
    lost = ok and r["id"] and 58 < int(r["id"]) < 1000000
    wr.append((t(r["client_ts_utc"]), "lost" if lost else ("ok" if ok else "fail")))

GOOD, BAD, LOST = "#0aac23", "#dc3c3d", "#f18a59"
INK, INK2, GRID, AXIS = "#191919", "#666666", "#e7e7e7", "#c2c2c2"
plt.rcParams.update({"font.family": "DejaVu Sans", "font.size": 10, "text.color": INK,
                     "axes.labelcolor": INK2, "xtick.color": INK2, "ytick.color": INK2})

fig, ax = plt.subplots(figsize=(13, 4.6), dpi=150)
fig.patch.set_facecolor("white")
Y_SYN, Y_WR = 1.0, 0.0
def strip(points, y, color, label, marker):
    if points: ax.scatter(points, [y] * len(points), s=34, marker=marker, c=color, linewidths=0, label=label, zorder=3)

strip([d for d, ok in syn if ok], Y_SYN, GOOD, "OK", "o")
strip([d for d, ok in syn if not ok], Y_SYN, BAD, "Failed", "o")
strip([d for d, s in wr if s == "ok"], Y_WR, GOOD, None, "o")
strip([d for d, s in wr if s == "fail"], Y_WR, BAD, None, "o")
strip([d for d, s in wr if s == "lost"], Y_WR, LOST, "Accepted, then lost (not in the restored DB)", "o")

# phases
ax.axvspan(T("09:59:37"), T("10:12:32"), color="#f2f2f2", zorder=0)
ax.text(T("10:06:05"), 1.62, "terraform apply\n(RDS restore 12 m 36 s)", ha="center", va="bottom", fontsize=8.5, color=INK2)

events = [("08:46:30", "Outage\ninjected"), ("09:48:00", "Decision:\nfail over"), ("10:31:04", "DNS switched\nto Singapore")]
for hms, lab in events:
    ax.axvline(T(hms), color=AXIS, lw=1, ls="--", zorder=1)
    ax.text(T(hms), 1.62, lab, ha="right" if "Decision" in lab else "center", va="bottom", fontsize=8.5, color=INK2)

def bracket(x0, x1, y, text, below=False):
    ax.annotate("", xy=(x0, y), xytext=(x1, y), arrowprops=dict(arrowstyle="<->", color=INK, lw=1.2))
    ax.text(x0 + (x1 - x0) / 2, y - 0.07 if below else y + 0.07, text, ha="center",
            va="top" if below else "bottom", fontsize=10, fontweight="bold")
bracket(T("08:46:50.147"), T("10:31:20.147"), 1.33, "RTO 1 h 44 min 30 s  (209 failed checks)")
bracket(T("08:09:40.508"), T("08:46:30.343"), -0.22, "RPO 36 min 50 s\n221 orders lost", below=True)
ax.text(T("09:40:00"), -0.16, "631 failed writes", ha="center", va="top", fontsize=9, color=INK2)

ax.set_yticks([Y_WR, Y_SYN], ["Write every 10 s\n(POST /api/items)", "Health check every 30 s\n(GET /ready)"])
ax.set_ylim(-0.75, 2.0)
ax.set_xlim(T("08:05"), T("11:12"))
ax.xaxis.set_major_locator(md.MinuteLocator(byminute=[0, 30]))
ax.xaxis.set_major_formatter(md.DateFormatter("%H:%M", tz=timezone.utc))
ax.set_xlabel("UTC, 2026-12-16")
for s in ("top", "right", "left"): ax.spines[s].set_visible(False)
ax.spines["bottom"].set_color(AXIS)
ax.tick_params(axis="y", length=0)
ax.grid(axis="x", color=GRID, lw=0.8, zorder=0)
ax.set_axisbelow(True)

ax.text(T("10:52:00"), 1.0 + 0.16, "Singapore", ha="center", fontsize=8.5, color=INK2)
ax.text(T("08:25:00"), 1.0 + 0.16, "Mumbai", ha="center", fontsize=8.5, color=INK2)

fig.suptitle("SIM-1.1: Mumbai region outage and failover to Singapore, as seen by external clients",
             x=0.01, ha="left", fontsize=13, fontweight="bold")
ax.legend(loc="upper left", bbox_to_anchor=(0.0, -0.2), ncol=3, frameon=False, fontsize=9, handletextpad=0.3, markerscale=1.2)
fig.text(0.99, 0.015, "Source: evidence/synthetic.csv, evidence/writes.csv (clients in us-east-1). Simulated outage in a lab.",
         ha="right", fontsize=8, color=INK2)
fig.tight_layout(rect=(0, 0.03, 1, 0.97))
fig.savefig(OUT, facecolor="white")
print("lost", sum(s == "lost" for _, s in wr), "fail", sum(s == "fail" for _, s in wr), "synfail", sum(not ok for _, ok in syn))
