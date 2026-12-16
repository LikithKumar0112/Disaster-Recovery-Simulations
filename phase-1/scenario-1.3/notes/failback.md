# Planned failback: Singapore → Mumbai (step 1 of Scenario 1.3)

Done 2026-12-16 as a planned maintenance, before building the warm standby. Full timestamped record:
[`evidence/failback.log`](../evidence/failback.log).

## Why a planned failback (and not a re-run of the failover in reverse)

- Mumbai holds the 221 orders lost in SIM-1.1 and is the production database the warm standby will replicate from.
- AWS would auto-start the stopped Mumbai RDS on ~2026-12-23; failing back removes that split-brain risk.
- Merging data needs **one writer at a time**: Singapore was frozen before Mumbai was un-fenced.

## Procedure and results (UTC)

| Time | Step | Result |
|---|---|---|
| 11:58:20 | Export rows written in Singapore after failover (ECS Exec) | 228 rows, ids 1000000-1000227 (`evidence/failback-singapore-export.json`) |
| 11:58:36 | **Freeze Singapore**: ECS autoscaling 0/0, desired 0 | Maintenance window starts; no writer anywhere |
| 11:58:38 | Start Mumbai RDS | available 12:03:58 |
| 12:03:58 | `terraform apply` production: ECS Exec on, autoscaling back to 2/6 | 1 added, 2 changed, 0 destroyed; no RDS change |
| 12:05:11 | Check Mumbai before import | 279 rows, newest 08:46:30.343 (= SIM-1.1 T_last_write): nothing written after the outage; ids 59-279 present |
| 12:05:31-45 | Import 228 rows with original ids and timestamps (`on conflict do nothing`, 4 batches) | 228 inserted |
| 12:06:00 | Move sequence to `max(id)`; verify | 507 rows; md5 of imported rows matches the export |
| 12:06:08-18 | Validate via Mumbai ALB | `/ready` 200 (20/20), read 507 rows, write 201 (`id 1000228`), targets healthy |
| 12:06:40 | `terraform apply` `envs/dns`: CNAME → Mumbai ALB (in code, not CLI) | 4/4 name servers updated |
| 12:07:37 | **Maintenance ends** | Service via DNS name: 200 |
| 12:08 | Production plan: no drift. Singapore RDS stopped (replaced by a read replica later) | |

**Maintenance window: 9 min 1 s. Data loss: none.** The 221 orders "lost" in SIM-1.1 are recovered.

## What this proves for the interview

- Failback is harder than failover: it's a data problem (two diverged databases), not a DNS problem.
- Moving the DR sequence to 1,000,000 during the incident is what made the merge a plain insert with no id
  conflicts.
- Verification used a checksum, not just a row count.
