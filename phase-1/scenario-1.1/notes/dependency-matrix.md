# Dependency matrix: SIM-1.1

Every row is proven by a command run as the responder (`AWS_PROFILE=responder`) on
2026-12-16 between 09:44:07 and 09:44:24 UTC. Raw output: [`evidence/dependency-checks.txt`](../evidence/dependency-checks.txt)
(produced by `dependency-checks.sh`).

Legend: ✅ usable copy in Singapore · ⚠️ partial · ❌ missing or unreachable

| # | Dependency | Where it lives (normally) | Usable copy in Singapore? | Proof (command → result) |
|---|---|---|---|---|
| 1 | Network | Mumbai VPC `10.20.0.0/16` | ⚠️ **Partial.** DR VPC `vpc-0fe31c8fd1ed8b291` (`10.30.0.0/16`, `octabyte-dr-vpc`) exists. No load balancer. | `aws ec2 describe-vpcs --region ap-southeast-1` → DR VPC + default VPC listed |
| 2 | Compute (ECS cluster, service, task definition) | ECS Fargate, ap-south-1 (Fargate: no AMI dependency) | ❌ **No.** No ECS cluster in Singapore. | `aws ecs list-clusters --region ap-southeast-1` → `"clusterArns": []` |
| 3 | Container image | ECR `octabyte-assignment-ecr-repo`, ap-south-1 | ❌ **No.** Singapore repo `octabyte-assignment-dr` exists but is **empty**; Mumbai ECR unreachable. ECR replication was never configured. | Singapore: `describe-images` → `"imageDetails": []`. Mumbai: `AccessDeniedException` (explicit deny) |
| 4 | Secrets (DB credentials) | RDS-managed secret in Secrets Manager, ap-south-1 | ❌ **No.** No secrets in Singapore; Mumbai secret unreachable. Secret replication never configured. | `aws secretsmanager list-secrets --region ap-southeast-1` → `[]` |
| 5 | Database | RDS `octabyte-production-db-restored`, ap-south-1 | ✅ **Yes.** Snapshot copy `octabyte-prod-pre-incident-20261216-0809`, data as of **08:09:47.810 UTC**, `available`. ⚠️ The two other snapshots (`octabyte-dr-baseline-20261215`, `octabyte-dr-db-final-20261216`) hold DR **test** data, not production; do not restore them. | `aws rds describe-db-snapshots --region ap-southeast-1 --snapshot-type manual` → 3 snapshots listed |
| 6 | Object storage | No uploads bucket in this app. ALB access-log bucket `octabyte-production-alb-logs-…` (ap-south-1) | ⚠️ **N/A for the app.** No customer data in S3. The Mumbai log bucket appears in `s3 ls` only because ListBuckets is a global call; its contents are in ap-south-1. | `aws s3 ls` → 4 buckets, none in Singapore |
| 7 | DNS | Route 53 (global service) | ✅ **Yes.** Zone readable and editable by the responder. Record still points to the **Mumbai ALB, TTL 300**. | `list-resource-record-sets` → `CNAME octabyte-production-alb-381232673.ap-south-1…`, `TTL 300` |
| 8 | **Terraform state** | S3 `octabyte-tfstate`, **ap-south-1** (all four environments, incl. DR) | ❌ **No. Blocker.** No copy outside Mumbai. Terraform cannot even plan the DR environment. | `aws s3 ls s3://octabyte-tfstate/` → `AccessDenied` (explicit deny). `terraform plan` (envs/dr) → `Unable to access object "dr/terraform.tfstate" … 403 Forbidden` |
| 9 | IAM (ECS task + execution roles) | IAM (global) | ⚠️ **Partial.** IAM is reachable (global). Only `octabyte-dr-vpc-flow-logs` exists; the DR ECS task/execution roles do not (Terraform would create them). | `aws iam list-roles` (prefix `octabyte-dr`) → `["octabyte-dr-vpc-flow-logs"]` |

## Additional dependencies found (not in the spec's list)

| Dependency | Status | Note |
|---|---|---|
| KMS key for the DB snapshot | ✅ | The copy was re-encrypted with Singapore's `aws/rds` key at copy time, so it doesn't depend on the Mumbai key |
| Application source code (to rebuild the image) | ✅ | In Git on the workstation (us-east-1), outside both regions |
| Terraform code, providers, modules | ✅ | In Git and the local `.terraform/` cache on the workstation; only the **state** is unreachable |
| Responder identity | ✅ | IAM and STS are global; the role works in Singapore, denied only in ap-south-1 |

## Summary

**The runbook claim "Infra is fully Terraformed, so just re-apply in the DR region" is false today.** Before
any rebuild can start, three gaps must be solved, in this order:

1. **Terraform state** is only in ap-south-1 → Terraform cannot run at all.
2. **Container image** exists only in the Mumbai ECR → nothing to deploy.
3. **DB credentials** exist only in the Mumbai Secrets Manager → a restored DB needs its credentials handled.

Only the **data** (the snapshot copy) and **DNS** are ready to use. The snapshot dates from 08:09:47.810 UTC,
so every order written after that is at risk (T_last_write was 08:46:30.343 UTC).
