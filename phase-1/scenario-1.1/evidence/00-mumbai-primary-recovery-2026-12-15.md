# Evidence: Mumbai primary environment recovery and deployment (2026-12-15)

**Status:** Implemented and tested successfully. Pre-requisite for Scenario 1.1. Not part of the outage simulation itself; no RTO/RPO is claimed here.

**Context:** The original Mumbai RDS instance had been deleted outside Terraform (lab environment).
It was restored from a manual snapshot into `octabyte-production-db-restored`, imported into
Terraform (`module.rds.aws_db_instance.this`), and the application tier was then deployed.

> Implementation note: the application under test is the repository's FastAPI service
> (`/health`, `/ready`, `/api/items`), not the illustrative "orders" API in the assignment pack.

## Terraform changes

| File | Change | Reason |
|---|---|---|
| `envs/production/main.tf` | ECS `subnet_ids = public_subnet_ids`, `assign_public_ip = true` | NAT Gateways disabled for lab cost; tasks need egress to ECR / Secrets Manager / CloudWatch. Inbound still restricted to the ALB SG. Mirrors the Singapore DR design. |
| `envs/production/terraform.tfvars` | `app_image = ...octabyte-assignment-ecr-repo:1308051` | Previous value `octabyte/app:latest` did not exist. Tag verified in ECR (pushed 2026-10-03). |
| `modules/rds` | New `apply_immediately` variable (default `false`) | Backup retention 0 -> 7 would otherwise wait for the Sunday maintenance window, blocking PITR (Scenario 1.2). Used once, then set back to `false`. |
| `modules/rds/main.tf` | `rds.force_ssl` `apply_method = "pending-reboot"` | Value `1` is the PG16 engine default; AWS reports it as `pending-reboot`, causing a perpetual Terraform diff. No change to the DB value. |

## Execution timeline (UTC)

| Time | Event |
|---|---|
| 17:59:17 | Remote state backed up (`/root/tfstate-backups/production-pre-ecs-apply-20261215T175917Z.tfstate`, serial 32, outside repo) |
| 18:00:32 | `terraform apply rds-immediate.tfplan` started (plan: 39 add, 2 change, 0 destroy; no RDS replacement) |
| 18:03:45 | First RDS `LatestRestorableTime` - PITR window begins |
| 18:09:04 | Apply complete: 39 added, 2 changed, 0 destroyed |
| 18:09:12 | RDS reboot (no failover) to apply custom parameter group |
| 18:10:02 | ECS service `octabyte-production-app` reached steady state (2/2 tasks) |
| 18:10:15 | RDS `available`, parameter group `in-sync` (reboot ~63 s) |
| 18:12:02 | End-to-end verification through ALB (below) |

## RDS state after apply

- `octabyte-production-db-restored`, PostgreSQL 16.15, db.t3.micro, single-AZ (lab cost decision)
- Backup retention 7 days, backup window 17:00-17:30 UTC; PITR available
- Deletion protection: enabled; final snapshot on delete: enabled
- Parameter group `octabyte-production-db-parameter-group` (in-sync); `rds.force_ssl=1`
- Log exports: `postgresql`, `upgrade`; Performance Insights enabled
- Master password managed by RDS in Secrets Manager (injected into ECS as secrets, never in Terraform/Git)

## Verification results

ALB: `http://octabyte-production-alb-381232673.ap-south-1.elb.amazonaws.com`

| Check | Result |
|---|---|
| ALB targets | 2/2 `healthy` (10.20.4.200, 10.20.29.238) |
| `GET /health` | `200 {"status":"ok"}` (0.39 s) |
| `GET /ready` (DB connectivity) | `200 {"status":"ready"}` (0.47 s) |
| `GET /api/items` (read) | 200, 4 pre-existing rows from snapshot; newest `id=4 "prod demo 2"` 2026-10-05 21:55:01 UTC |
| `POST /api/items` (write) | 201, `id=5 "MUMBAI-VERIFY-20261215-post-deploy"` 2026-12-15 18:12:03.98 UTC |
| Read-after-write | 5 rows, newest is the verification record |
| `GET /` | 200 |
| Direct `task-public-ip:8000/health` from internet | Blocked (timeout) - app SG only allows the ALB SG |

## Post-apply drift remediation (18:15-18:20 UTC)

| Item | Action | Result |
|---|---|---|
| Production `apply_immediately true -> false` | State-only apply | Applied; no AWS API change |
| DR ECS service `enable_execute_command` (enabled manually) | Added `enable_execute_command` variable to `modules/ecs` (default `false`); DR sets `true` | Codified; no service update needed |
| DR task role inline policy `TemporaryECSExecPermissions` (created manually) | Replaced by Terraform-managed `octabyte-dr-ecs-task-exec` (DR apply: 1 added, 0 changed, 0 destroyed); manual policy deleted | `aws ecs execute-command` into DR task verified working with only the managed policy |
| Final check | `terraform plan -detailed-exitcode` in `envs/production` and `envs/dr` | Both exit 0 - **no drift** |

DR state backup before change: `/root/tfstate-backups/dr-pre-ecs-exec-20261215T181556Z.tfstate` (serial 95).

## Known limitations

- Single-AZ RDS and public-subnet ECS tasks are lab cost trade-offs, not production recommendations.
- HTTP only on the ALB (no TLS certificate in this lab).
