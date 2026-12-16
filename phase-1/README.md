# Phase 1: Disaster Recovery Engineering

> Self-built simulation lab, not production incidents. Based on the SRE Incident Simulation Assignment
> Pack (`Disaster recovery.docx` in the repository root).

| Scenario | Status | Result |
|---|---|---|
| [1.1 Single-region environment failure](scenario-1.1/) | Done (reconciliation deferred to 1.4) | RTO 1 h 44 min 30 s, RPO 36 min 50 s |
| 1.2 Data corruption and point-in-time recovery | Not started | |
| [1.3 Warm standby with automated failover](scenario-1.3/) | In progress: steps 1-3 done (failback, state per region, image + secret replication) | Target RTO 30 min / RPO 5 min |
| 1.4 Game day: failover and failback | Not started | |

## Folder layout

```
phase-1/
  tools/            measurement tools shared by all scenarios (synthetic monitor, write generator)
  scenario-1.1/     one folder per scenario, same layout in each:
    README.md         summary and a map of every file
    incident-log.md, status-updates.md, decision.md, dependency-matrix.md, validation.md
    rto-rpo.md, rca.md, runbook.md, preventive-changes.md
    chaos/            fault injection scripts
    setup/            how the lab was prepared before the incident
    evidence/         raw data (CSVs, command output)
    terraform/        notes on Terraform changes (code lives in /Terraform)
```
