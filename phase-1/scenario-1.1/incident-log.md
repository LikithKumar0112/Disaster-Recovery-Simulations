# Incident log: Scenario 1.1, single-region environment failure (simulated)

> Self-built simulation lab, not a production incident.

```
Incident:  SIM-1.1 - Mumbai (ap-south-1) regional outage     Severity: SEV-<n>
Commander: <you>                                              Start (detected): <UTC>
Identity:  AWS_PROFILE=responder (from injection onwards)
```

Rule: every action is preceded by a written HYPOTHESIS or DECISION.

| Time (UTC) | Who | Event / Observation / Action | Evidence link |
|---|---|---|---|
| 2026-12-16 08:08:50 | setup | Synthetic monitor started (`/ready`, 30 s) | evidence/synthetic.csv |
| 2026-12-16 08:09:28 | setup | 50 seed records written (ids 8-57) | evidence/seed.csv |
| 2026-12-16 08:09:40 | setup | Write generator started (10 s) | evidence/writes.csv |
| 2026-12-16 08:09:47 | setup | T_snapshot: manual snapshot of Mumbai RDS | evidence/04-pre-injection-baseline-2026-12-16.md |
| 2026-12-16 08:16:04 | setup | Snapshot copy available in ap-southeast-1 | evidence/04-pre-injection-baseline-2026-12-16.md |
| | admin | Fault injected (`chaos/inject-region-outage.sh`) | chaos/injection.log |
| | me | | |
