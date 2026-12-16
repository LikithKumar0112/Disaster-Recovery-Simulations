# Terraform changes for Scenario 1.1

The Terraform code lives in the repository's `Terraform/` folder, not here; this file lists what
Scenario 1.1 changed and why. Preventive changes (the "fix as code") are Scenario 1.3: see
[`../preventive-changes.md`](../preventive-changes.md).

## Before the incident (setup)

| File | Change | Why |
|---|---|---|
| `Terraform/envs/shared` | `$10` / `$25` budgets; `incident-responder` IAM role with a self-modification guard | Cost guardrails (spec 0.2); separate incident identity (spec 9.1) |
| `Terraform/envs/dns` (new) | Route 53 zone `octabyte-drlab.test`, `api` CNAME → Mumbai ALB, TTL 300 | The architecture's DNS (spec 2.0) |
| `Terraform/envs/dr/backend.tf` | DR state moved from a local file to `s3://octabyte-tfstate` (ap-south-1) | Matches the inherited architecture (state in the primary region) |
| `Terraform/envs/dr` | `dr_app_stack_enabled` switch with `moved` blocks; set to `false` | DR region starts "empty per runbook" |
| `Terraform/modules/ecs` | `enable_execute_command` variable | ECS Exec into DR tasks (used for the sequence fix) |
| `Terraform/modules/rds` | `apply_immediately` variable; `rds.force_ssl` apply method | Enable backups/PITR without waiting for the maintenance window |

## During the incident

| File | Change | Why |
|---|---|---|
| `Terraform/envs/dr/backend.tf` | Bucket → `octabyte-tfstate-apse1-897545289989` (ap-southeast-1) | Original state unreachable (403) |
| `Terraform/modules/rds` | New optional `snapshot_identifier` (default `null`) | Module could only create an empty database |
| `Terraform/envs/dr` | `db_snapshot_identifier` variable; `dr_app_stack_enabled = true` | Restore production data in Singapore |

## Manual steps forced during the incident (RCA action items)

| Step | Why it could not be code | Follow-up |
|---|---|---|
| Created bucket `octabyte-tfstate-apse1-…` with the CLI | A backend bucket cannot be created by the configuration that uses it | Manage it from a bootstrap configuration (1.3) |
| Route 53 record changed with the CLI | `envs/dns` state was in ap-south-1 | Fix `envs/dns` before any apply there |
| `setval` on the DB sequence via ECS Exec | Data change, not infrastructure | Script it as part of promotion (1.3) |
