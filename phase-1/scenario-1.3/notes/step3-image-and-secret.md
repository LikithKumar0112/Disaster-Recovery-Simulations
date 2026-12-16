# Step 3: image and credentials available in the DR region

Done 2026-12-16. Log: [`evidence/step3.log`](../evidence/step3.log). Impact measured with a 5-second synthetic
check: [`evidence/secret-switch-synthetic.csv`](../evidence/secret-switch-synthetic.csv).

## What changed (all Terraform, `envs/production`)

| Change | File |
|---|---|
| DB master password moved from RDS-managed to **our own secret, replicated to ap-southeast-1** | `db-secret.tf`, `modules/rds` |
| Password generated as an **ephemeral** value and written with **write-only** arguments (`password_wo`, `secret_string_wo`): it is not in the plan, the state or Git. Rotate by bumping `db_password_version` | `db-secret.tf` |
| ECS reads the secret ARN **from the secret version**, so tasks can't start before the secret has a value (implicit dependency instead of a module-wide `depends_on`) | `main.tf` |
| **ECR replication** ap-south-1 → ap-southeast-1 for `octabyte-assignment-ecr-repo` | `ecr-replication.tf` |

Why the secret change was required: AWS does not support creating a read replica when the source DB manages
its master password with Secrets Manager (RDS user guide, "Password management with Amazon RDS and AWS
Secrets Manager", limitations). The RDS-managed secret also existed only in Mumbai.

## Results

| Check | Result |
|---|---|
| RDS change | In place, 1 min 33 s; **no replacement** |
| Secret replica in Singapore | `InSync` |
| Write after the change | 201, `id 1000229` |
| Image in Singapore | `release-1308051`, digest `sha256:b3a13fdc…` = Mumbai digest |
| Production drift afterwards | None |

## Customer impact: 3 min 45 s of 503s (estimate was 1-2 min)

503s from 12:26:28 to 12:30:08 UTC (40 of 65 checks at 5 s); recovered 12:30:13.

**Why longer than estimated:** the ECS module has `ignore_changes = [task_definition]` (CI owns deployments),
so Terraform registered the new task definition but **did not roll the service**. The running tasks kept the
old password, which stopped working as soon as RDS applied the new one. Fixed by rolling the service to the
new revision by hand (12:28:27; stable 12:31:07).

**Lesson for credential changes:** a password change is a deployment. Either deploy the new task definition
in the same change, or (better) use a rotation scheme where old and new credentials overlap
(Secrets Manager alternating-users rotation) so running tasks never hold an invalid password.

## Two ECR findings (spec question)

1. **Replication only copies pushes made after it is enabled.** Images already in the repository stay in
   Mumbai only. That is why DR had no image in SIM-1.1, and why enabling replication *during* an outage is
   useless.
2. **Re-pushing an existing tag with the same digest does not replicate either:** ECR treats it as a no-op
   (`already exists`), so no push event fires. The current image had to be pushed under a **new tag**
   (`release-1308051`), which replicated in ~40 s.

The Singapore repository was auto-created by replication; it is brought under Terraform in step 4.
