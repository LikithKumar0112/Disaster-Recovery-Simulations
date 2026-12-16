# Incident log: SIM-1.3 re-test (Mumbai outage with warm standby)

> Self-built simulation lab, not a production incident. Rows reconstructed from the evidence named in the
> last column (terminal output, logs, CSVs, RDS events). Steps without a recorded time say so.

**Incident commander:** Likith Kumar
**Started (T_inject):** 13:59:36 UTC (`evidence/injection.log`)
**Detected:** 13:59:48.980 UTC, first failed synthetic check

| Time (UTC) | Who | Event / observation / action | Evidence |
|---|---|---|---|
| 13:59:33-36 | admin | Injection: Mumbai ECS → 0, RDS left running (`STOP_DB=no`, it has a replica), responder denied ap-south-1 | evidence/injection.log |
| 13:59:38.976 | writer | Last successful order in Mumbai: id 1000254 | evidence/writes.csv |
| 13:59:48.980 | monitor | First failed check (503). Writes fail from 13:59:48 | evidence/synthetic.csv |
| ~14:00-14:02 | Route 53 | Health checkers mark Mumbai unhealthy; name servers start answering Singapore. **No human action** | screenshots/01-route53-health-check.png |
| 14:02:18.980 | monitor | **Reads restored via Singapore** (automatic DNS failover). Writes still fail (500, read-only replica) | evidence/synthetic.csv, writes.csv |
| 14:03:53 | me | Confirmed identity (responder); `dig` → Singapore ALB, TTL 60; Mumbai ECS → AccessDenied; Singapore cluster listed | terminal output |
| not timestamped (~14:05-14:14) | me | **Followed runbook v1 (SIM-1.1) by mistake**: re-created the state bucket (already existed), enabled versioning (already on), edited `envs/dr/backend.tf` with a literal `$B`, `terraform init` failed. No infrastructure impact; file restored from Git | terminal output |
| ~14:15 | me | Realised runbook v1 is superseded; switched to runbook v2 and restored the DR backend file from Git | |
| before 14:20:51 | me | Replica data recorded before promotion: 534 rows, max id 1000254 at 13:59:39.293 = last acknowledged write | evidence/replica-before-promotion.txt |
| before 14:20:51 | me | DECISION: promote Singapore replica. Mumbai unreachable (ECS AccessDenied), no ETA, replica current (max id 1000254). | |
| 14:20:51 | me | RAN `aws rds promote-read-replica` (backup retention 7) | terminal output |
| 14:21:08.976 | writer | **First successful order in Singapore** (id 1000272): writes restored 17 s after the promote command | evidence/writes.csv |
| 14:22:12-14:22:34 | RDS | "Promoted Read Replica to a stand-alone database instance", then one restart: 1 failed check + 1 failed write | screenshots/04-rds-promotion-events.png |
| 14:26:22 | me | `wait db-instance-available` returned | terminal output |
| 14:27:19 | me | Validation write: id 1000309, HTTP 201 | terminal output |
| 14:31:44 | admin | Simulation ended (deny policy removed only) | evidence/closeout.log |
| 14:31:50 | admin | **Fenced Mumbai**: RDS stopped (allowed now: no replicas), ECS stays 0/0 | evidence/closeout.log |
| 14:34-14:37 | me | Code updated: production fenced (0/0/0), DR DB standalone primary, DNS records + health check → Singapore. No drift | evidence/closeout.log |
| 14:37:34 | me | Generators stopped. Since write recovery: 0 failures except the promotion restart | evidence/closeout.log |

## Measured

| | Value |
|---|---|
| Read RTO | **2 min 30 s** (13:59:48.980 → 14:02:18.980), automatic |
| Write RTO | **21 min 30 s** (13:59:38.976 → 14:21:08.976) |
| RPO | **0 s**: last acknowledged order (1000254) present on the replica |
| Time to decide and promote | 18 min 33 s from first failure to the promote command, incl. ~10 min on the wrong runbook |
