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

Evidence: [`dependency-matrix.md`](notes/dependency-matrix.md), [`incident-log.md`](incident-log.md).

## Recovery and measured results

| Metric | Policy | Measured | Source |
|---|---|---|---|
| RTO | 4 h | **1 h 44 min 30 s** | `evidence/synthetic.csv` |
| RPO | 1 h | **36 min 49.835 s** | `evidence/writes.csv` vs restored `max(created_at)` |
| Orders lost | n/a | **221** (ids 59-279), recoverable from the Mumbai DB | `evidence/dr-restored-items.json` |
| Validation before DNS switch | n/a | H1-H6 all passed | [`validation.md`](notes/validation.md) |

![RTO/RPO timeline built from the synthetic monitor and write generator CSVs](evidence/rto-timeline.png)

Breakdown of where the time went: [`rto-rpo.md`](notes/rto-rpo.md). Over half of the RTO was triage and inventory.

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

## Files

**Read these** (the deliverables):

| File | What it is |
|---|---|
| [`rca.md`](rca.md) | Blameless postmortem: root cause, the four assignment questions, action items |
| [`runbook.md`](runbook.md) | Corrected failover runbook v1 (superseded by Scenario 1.3's v2) |
| [`preventive-changes.md`](preventive-changes.md) | What had to be built so this doesn't happen again |
| [`incident-log.md`](incident-log.md) | Every observation, command and decision with a UTC time |

**Supporting material:**

| Folder | What's in it |
|---|---|
| [`notes/`](notes/) | Working documents from the incident: [dependency matrix](notes/dependency-matrix.md), [fail-over decision](notes/decision.md), [validation](notes/validation.md), [RTO/RPO calculation](notes/rto-rpo.md), [status updates](notes/status-updates.md), [Terraform changes](notes/terraform-changes.md), and [`setup/`](notes/setup/) (how the lab was prepared beforehand) |
| [`chaos/`](chaos/) | Fault-injection and restore scripts, IAM deny policy |
| [`evidence/`](evidence/) | Raw data only: `synthetic.csv` (RTO source), `writes.csv` (RPO source), command output, the chart, and `screenshots/` (5xx alarm, the alarm email that cleared itself at 08:55, ALB metrics in both regions) |

Measurement tools: [`../tools/`](../tools/).

## What happened next

Planned failback to Mumbai with all 221 orders recovered, then the DR redesign and re-test:
[Scenario 1.3](../scenario-1.3/). The lab was torn down afterwards
([`../teardown/`](../teardown/)).
