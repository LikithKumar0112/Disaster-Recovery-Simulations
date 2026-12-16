# Scenario 1.1: Single-region environment failure

**Simulated a full AWS regional outage of Mumbai (ap-south-1) and rebuilt the service in Singapore
(ap-southeast-1) from Terraform and a snapshot copy. Measured RTO 1 h 44 min 30 s, RPO 36 min 50 s.**

> This is a self-built simulation lab, not a production incident.

## Architecture

**Before the incident**: everything that matters lives in Mumbai; Singapore is "empty per runbook".

```mermaid
flowchart LR
  U[Clients<br/>us-east-1 workstation] -->|api.octabyte-drlab.test<br/>CNAME, TTL 300| R53[Route 53]
  R53 --> ALB1
  subgraph MUM[ap-south-1 Mumbai, PRIMARY]
    ALB1[ALB] --> ECS1[ECS Fargate x2] --> RDS1[(RDS PostgreSQL)]
    ECR1[ECR image] -.-> ECS1
    SM1[Secrets Manager] -.-> ECS1
    TF[(S3: ALL Terraform state)]
  end
  subgraph SIN[ap-southeast-1 Singapore, DR]
    VPC2[VPC + security groups only]
    SNAP[(Snapshot copy 08:09:47)]
    ECR2[ECR repo, empty]
  end
```

**After failover**: the app tier was rebuilt in Singapore. When Mumbai became reachable again it was verified fenced (ECS 0, RDS stopped).

```mermaid
flowchart LR
  U[Clients] -->|CNAME changed manually| R53[Route 53]
  R53 --> ALB2
  subgraph SIN[ap-southeast-1 Singapore, now PRIMARY]
    ALB2[ALB] --> ECS2[ECS Fargate x1] --> RDS2[(RDS restored from snapshot<br/>new managed secret)]
    ECR2[ECR: image rebuilt from Git] -.-> ECS2
    TF2[(S3: DR Terraform state,<br/>seeded from a backup)]
  end
  subgraph MUM[ap-south-1 Mumbai, unreachable]
    X[ECS 0, RDS stopped,<br/>state + image + secret stranded]
  end
```

## The incident

- **Page:** synthetic checks failing (503), CloudWatch alarm `octabyte-production-alb-5xx-rate`.
- **Constraints:** responder identity denied every ap-south-1 API; no ETA from AWS; authority to fail over.
- **Injection:** [`chaos/`](chaos/) scaled the Mumbai ECS service to 0, stopped RDS and attached a
  region-deny policy to the responder role (assignment pack 9.1).

## Investigation highlights

1. **Terraform could not run at all.** All state, including the DR environment's, was in the failed
   region: `terraform plan` → `403 Forbidden` on `dr/terraform.tfstate`. The expected local copy was
   0 bytes; recovery used a backup in a new Singapore bucket.
2. **No container image in Singapore.** Rebuilt from the production commit (`1308051`) and pushed.
3. **The RDS module could only create an empty database.** Added `snapshot_identifier`.
4. **Restored ID sequence collided with lost orders.** The first DR write got id 74, which already existed in
   Mumbai. Moved the sequence to 1,000,000 before switching traffic.
5. **DNS Terraform was blocked too**, so the record was changed manually. Its state still points at Mumbai:
   a routine apply after recovery would fail traffic back to the dead region.

Evidence: [`dependency-matrix.md`](dependency-matrix.md), [`incident-log.md`](incident-log.md).

## Recovery and measured results

| Metric | Policy | Measured | Source |
|---|---|---|---|
| RTO | 4 h | **1 h 44 min 30 s** | `evidence/synthetic.csv` |
| RPO | 1 h | **36 min 49.835 s** | `evidence/writes.csv` vs restored `max(created_at)` |
| Orders lost | n/a | **221** (ids 59-279), recoverable from the Mumbai DB | `evidence/dr-restored-items.json` |
| Validation before DNS switch | n/a | H1-H6 all passed | [`validation.md`](validation.md) |

![RTO/RPO timeline built from the synthetic monitor and write generator CSVs](evidence/rto-timeline.png)

Breakdown of where the time went: [`rto-rpo.md`](rto-rpo.md). Over half of the RTO was triage and inventory.

## Preventive engineering

[`preventive-changes.md`](preventive-changes.md): per-region Terraform state, ECR and RDS backup
replication, secret replicas, Route 53 failover with health checks, warm standby, scripted fencing.
These are implemented in Scenario 1.3.

## What I'd do differently in real production

- Run the app tier in private subnets with VPC endpoints instead of public IPs (a lab cost trade-off here).
- Never rely on a manual snapshot for DR: replicated backups or a read replica, with a tested RPO.
- Keep Terraform state for each region in that region, and the DNS state somewhere neither region can take down.
- Test the runbook in the DR region on a schedule, not for the first time during an outage.

## Implementation differences from the assignment pack

| Assignment | This lab | Why |
|---|---|---|
| EC2 Auto Scaling group | ECS Fargate | Existing application platform; "ASG to 0" = ECS desired 0 + autoscaling 0/0 |
| `/health` checks the DB | `/ready` checks the DB (`/health` is liveness only) | Existing app; monitors use `/ready` |
| `/orders` API | `/api/items` | Existing FastAPI app; rows carry `id` + `created_at`, enough for RPO |
| VPC 10.10.0.0/16 | 10.20.0.0/16 (Mumbai), 10.30.0.0/16 (Singapore) | Existing network |

## Documents

- [`rca.md`](rca.md): blameless postmortem with the four assignment questions
- [`runbook.md`](runbook.md): corrected failover runbook (v1)
- [`incident-log.md`](incident-log.md): timestamped log
- [`decision.md`](decision.md): fail over vs wait
- [`status-updates.md`](status-updates.md): stakeholder updates

## What's in this folder

| Path | What it is | When it was made |
|---|---|---|
| `README.md` | This summary (portfolio entry point) | After the incident |
| **Incident documents** | | |
| `incident-log.md` | Every observation, hypothesis, command and decision with a UTC time | During |
| `status-updates.md` | The updates sent to the "CTO" every 30 min | During |
| `dependency-matrix.md` | For each dependency: where it lives, is there a copy in Singapore, proof | During (triage) |
| `decision.md` | The case for failing over vs waiting, and the call | During |
| `validation.md` | Health criteria defined in advance, and their results before/after the DNS switch | During |
| `rto-rpo.md` | RTO and RPO calculated from raw evidence, with a time breakdown | After |
| `rca.md` | Postmortem: root cause, contributing factors, answers to the spec questions, action items | After |
| `runbook.md` | How to do this next time, corrected with everything we learned | After |
| `preventive-changes.md` | The fixes to build in Scenario 1.3 | After |
| **Scripts** | | |
| `chaos/inject-region-outage.sh` | Breaks Mumbai (the fault injection) | Before |
| `chaos/restore-region.sh` | Undoes the injection (abort / failback) | Before |
| `chaos/region-deny-policy.json` | The IAM deny policy from the spec | Before |
| `chaos/injection.log` | Timestamped record of the injection run | During |
| `chaos/README.md` | How the chaos scripts work | Before |
| `dependency-checks.sh` | Runs the 9 dependency checks as the responder and saves the output | During |
| **`setup/`**: how the lab was prepared (not part of the incident) | | |
| `00-mumbai-primary-recovery-…` | Mumbai app tier deployed and verified | 2026-12-15 |
| `01-incident-responder-role-…` | Responder IAM role and its tests | 2026-12-16 |
| `02-dr-state-migration-to-s3-…` | DR Terraform state moved into the Mumbai bucket | 2026-12-16 |
| `03-singapore-teardown-…` | Singapore reset to "empty per runbook" | 2026-12-16 |
| `04-pre-injection-baseline-…` | Seed data, T_snapshot, snapshot copy | 2026-12-16 |
| **`evidence/`**: raw data only | | |
| `synthetic.csv` | Health check every 30 s (source of the RTO) | Continuous |
| `writes.csv` | Every write attempt every 10 s (source of the RPO) | Continuous |
| `seed.csv` | The 50 seed orders | Before |
| `triage-outside.txt` | dig + curl output from the outside check | During |
| `dependency-checks.txt` | Output of `dependency-checks.sh` | During |
| `dr-validation.txt` | Validation command output | During |
| `rto-timeline.png` | Chart of the outage built from the two CSVs (`../tools/rto_timeline_chart.py` + `chart-config.json`) | After |
| `screenshots/` | Console captures: 5xx alarm (01), alarm email showing it cleared itself at 08:55 (02), ALB metrics Mumbai (03) and Singapore (04) | After (historical data) |
| `dr-restored-items.json` | All rows in the restored DB before any new write (`max(id)` = 58) | During |
| `terraform/README.md` | The Terraform changes this scenario made (code lives in `/Terraform`) | After |

The measurement tools themselves are in [`../tools/`](../tools/).

> **Update:** planned failback to Mumbai completed (12:07 UTC) with no data loss and the 221 orders recovered
> ([`../scenario-1.3/failback.md`](../scenario-1.3/failback.md)); Scenario 1.3 then rebuilt the DR design and
> re-tested it ([`../scenario-1.3/`](../scenario-1.3/)). The section below is the state at 1.1 close-out only.

## Current state (after close-out, 2026-12-16 11:10 UTC)

- **Singapore is the primary.** DNS points there, in code and in Route 53. Stable since recovery:
  77 health checks and 228 writes, 0 failures.
- **Mumbai is fenced**: ECS 0/0, RDS stopped. ⚠️ AWS auto-starts the stopped RDS around
  **2026-12-23 08:46 UTC**. Do not run `terraform apply` in `Terraform/envs/production`: it would scale ECS back to 2.
- **221 lost orders** are still only in the Mumbai database; reconciled during the planned failback (Scenario 1.4).
- DR Terraform state lives in `s3://octabyte-tfstate-apse1-897545289989` (Singapore); the old Mumbai copy is
  renamed `…STALE-before-SIM-1.1-do-not-use`.
