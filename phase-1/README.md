# Phase 1: Disaster Recovery Engineering

> Self-built simulation lab, not production incidents. Based on the SRE Incident Simulation Assignment
> Pack ([`docs/assignment-spec-disaster-recovery.docx`](../docs/assignment-spec-disaster-recovery.docx)).

| Scenario | Status | Result |
|---|---|---|
| [1.1 Single-region environment failure](scenario-1.1/) | Done (lost orders recovered in 1.3 failback) | RTO 1 h 44 min 30 s, RPO 36 min 50 s |
| 1.2 Data corruption and point-in-time recovery | Out of scope | |
| [1.3 Warm standby with automated failover](scenario-1.3/) | Done | Read RTO 2 min 30 s, write RTO 21 min 30 s, RPO 0 s |
| 1.4 Game day: failover and failback | Out of scope (failback done in 1.3) | |

Scenarios 1.2 and 1.4 were deliberately left out to keep the scope to one complete
break → fix → prove loop. The lab was torn down afterwards: [`teardown/`](teardown/).

## Folder layout (same in every scenario)

```
scenario-1.x/
  README.md      start here: summary, results, links
  *.md           the deliverables (RCA, runbook, ADR, incident log)
  notes/         working documents and build steps
  evidence/      raw data: CSVs, logs, screenshots, chart
tools/           measurement tools shared by all scenarios
teardown/        how the lab was removed, and what was kept
```
