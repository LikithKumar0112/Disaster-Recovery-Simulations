# Step 4: warm standby in Singapore

Done 2026-12-16. Log: [`evidence/step4.log`](../evidence/step4.log).

## What runs in Singapore now

| Component | Detail |
|---|---|
| **RDS read replica** `octabyte-dr-db` | Cross-region replica of `octabyte-production-db-restored`, encrypted with the Singapore `aws/rds` key. Read-only until promoted. Built in 23 min 9 s (one-time cost, paid before any incident) |
| **App tier** | ALB + 1 ECS task, running the **replicated production image** (`release-1308051`, same digest as Mumbai) with the **replicated secret** |
| **Uploads replica bucket** | Destination of S3 cross-region replication from `octabyte-uploads-aps1-…` (production) |
| ECR repository | Auto-created by replication; imported into Terraform |

Code: `modules/rds` (replica mode: `replicate_source_db`, `kms_key_id`), `envs/dr/main.tf`,
`envs/dr/uploads-replica.tf`, `envs/production/uploads.tf`.
Cross-region values (source DB ARN, secret ARN, bucket names) are passed as variables, never read from the
other region's state.

## Validation (2026-12-16 13:15 UTC)

| Check | Result |
|---|---|
| DR `/ready` | 200, target healthy |
| Row count Mumbai vs Singapore | 509 = 509 |
| **Write in Mumbai → visible in Singapore** | **1.36 s** (`id 1000230`; measured from us-east-1, includes HTTP round trips) |
| Write in Singapore | 500: the replica is read-only (expected; promotion is a human decision, see ADR) |
| S3 object Mumbai → Singapore | `COMPLETED` in < 30 s |
| Drift (production, dr) | None |

## Findings

1. **Turning an existing DB into a replica is a replacement, not a modify.** Terraform planned an *in-place
   update* (`+ replicate_source_db`); applying it would have failed or done something undefined. Used an
   explicit `-replace` after taking a safety snapshot (`octabyte-dr-db-pre-replica-20261216`).
2. **A stopped RDS instance can't be snapshotted**: it had to be started first (safe: no app could write).
3. **CloudWatch `ReplicaLag` showed 55 s while real lag was ~1 s.** On PostgreSQL the metric measures time
   since the last replayed transaction, so it climbs while the primary is idle. Alert on lag only with a
   heartbeat write, or you get false alarms.
4. **Same ECS trap as step 3:** the service ignores task-definition changes, so it was rolled to the new
   revision by hand (`update-service`). This belongs in the runbook for every task-definition change.
5. **S3 replication copies deletes** (delete markers) so DR shows the same view after failover. It therefore
   does not protect against a bad delete: versioning does (Scenario 1.2). Permanent version deletes are
   never replicated.

## Cost while running

Replica ≈ $0.67/day, ALB ≈ $0.84/day (incl. IPs), 1 task ≈ $0.49/day: **≈ $2/day** (≈ $65/month, as in
`cost-estimate.md`). Torn down between exercises.
