# Disaster Recovery Simulations on AWS

I broke a production-style AWS stack on purpose by simulating a full outage of the Mumbai region. I recovered
it the hard way, measured how bad it was, redesigned the DR architecture, then ran the same outage again to
prove the fix.

> Self-built simulation lab on my own AWS account, not a real production incident. Every number below
> comes from raw CSVs recorded by external clients during the tests.

| | Before: backup & restore | After: warm standby |
|---|---|---|
| Time until users could read again (RTO) | 1 h 44 min | **2 min 30 s**, automatic |
| Time until users could write again | 1 h 45 min | **21 min 30 s** |
| Data lost (RPO) | 36 min 50 s, **221 orders** | **0 s, 0 orders** |
| Monthly DR cost | ≈ $0 | ≈ $65 |

![Re-test timeline: reads recover automatically after 2.5 minutes, writes after promotion, no data lost](phase-1/scenario-1.3/evidence/rto-timeline.png)

## Start here

1. **[Scenario 1.1: the outage](phase-1/scenario-1.1/)**. The "fully Terraformed, just re-apply in the
   other region" runbook failed: Terraform state, the container image and the DB secret were all stuck in the
   dead region. Read the [postmortem (RCA)](phase-1/scenario-1.1/rca.md).
2. **[Scenario 1.3: the fix and the re-test](phase-1/scenario-1.3/)**. Cross-region read replica,
   replicated image, secret and uploads, Route 53 health-checked failover, per-region Terraform state.
   Read the [architecture decision (ADR)](phase-1/scenario-1.3/adr-001-dr-strategy.md).
3. **[Runbook v2](phase-1/scenario-1.3/runbook-v2.md)**. What an on-call engineer does at 3 a.m.

## Stack

AWS (ECS Fargate, RDS PostgreSQL, ALB, Route 53, S3, ECR, Secrets Manager, CloudWatch, IAM) ·
Terraform · Python (FastAPI app, measurement tools) · Docker · Jenkins

## Repository map

| Path | What it is |
|---|---|
| [`phase-1/`](phase-1/) | **The DR project**: one folder per scenario, shared measurement tools, teardown record |
| [`Terraform/`](Terraform/) | All infrastructure: `modules/` and one root per environment (`production` = Mumbai, `dr` = Singapore, `dns`, `shared`) |
| [`app/`](app/) | The application under test: a small FastAPI + PostgreSQL orders API |
| `Jenkinsfile`, `scripts/`, `docker-compose.yml` | CI/CD pipeline and local run |
| [`docs/`](docs/) | The [base platform](docs/base-platform/README.md) this project started from, and the assignment spec |

## Status

Done: Scenarios 1.1 and 1.3. The AWS lab was **torn down** after the project
([`phase-1/teardown/`](phase-1/teardown/)), so the Terraform code here describes the last deployed state
and isn't running anywhere.
