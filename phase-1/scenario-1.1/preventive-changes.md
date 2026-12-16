# Preventive changes from SIM-1.1 (input for Scenario 1.3)

Each item traces back to something that slowed recovery or lost data in SIM-1.1.
Target after these changes: **RTO 30 min / RPO 5 min** (board requirement, Scenario 1.3).

| # | Change (all in code) | Fixes this SIM-1.1 finding | Expected effect | Spec 1.3 item |
|---|---|---|---|---|
| P1 | **Terraform state per region**: DR state in a Singapore bucket, primary in Mumbai; compare `use_lockfile` vs DynamoDB locking | `terraform plan` failed with 403 for DR and DNS; recovery relied on a hand-made bucket and an ad-hoc backup | Terraform works in DR with no manual steps | "Move Terraform state so the DR region doesn't depend on the primary" |
| P2 | **ECR cross-region replication** ap-south-1 → ap-southeast-1 (and re-push current images, since replication does not copy existing ones) | No image in Singapore; rebuilt from source; transitive deps not pinned | Same image digest in both regions | "Enable ECR cross-region replication" |
| P3 | **RDS cross-region automated backup replication** or a **cross-region read replica** (compare RPO, cost, promotion steps) | Only a manual snapshot existed in Singapore; RPO 36 min 50 s; restore took 12 min 36 s | RPO ≤ 5 min; replica promotion avoids the restore wait | "Enable RDS cross-region automated backup replication, or a read replica" |
| P4 | **Secrets Manager replica** (or document that the RDS-managed secret is recreated on restore/promotion) | DB credentials existed only in Mumbai | Credentials available in DR without a restore | "Add Secrets Manager replica secrets" |
| P5 | **Route 53 failover routing + health checks** on `/ready`, record TTL 60 s, managed from region-independent state | DNS changed by hand (code now out of sync); TTL 300 s added up to 5 min | Automatic DNS failover; ≤ 60 s client switch | "Configure Route 53 failover routing with health checks" |
| P6 | **Warm standby**: DR app tier deployed at minimum scale (ALB + ECS desired 0 or 1) instead of built during the incident | Rebuild + validation took ~30 min of the RTO | DR ready in minutes | "Make the DR environment deployable at minimum scale" |
| P7 | **Sequence offset in DR** as part of promotion (scripted `setval` well above the primary's range) | Restored sequence collided with lost ids (74 duplicated) | No duplicate ids after any failover | (split-brain prevention) |
| P8 | **Fencing script** for the old primary (ECS 0 + autoscaling 0/0, RDS security group lock) | Mumbai not fenced; RDS auto-starts after 7 days; `envs/dns` apply would fail back | One writable primary, guaranteed | (split-brain prevention) |
| P9 | **Scripted recovery** (stretch goal) and pre-written triage commands | Triage + inventory took 58 min (over half of the RTO) | Triage in < 15 min; repeatable recovery | "Stretch goal: script the entire recovery" |
| P10 | **No ClickOps**: anything created during a test or incident is imported into code or deleted the same day | Hand-made RDS instances blocked Terraform; manual bucket and DNS change during the incident | Code matches reality | (drift) |
| P11 | **Lock file for Python dependencies** | Rebuilt image not byte-identical to production | Reproducible builds | (image integrity) |
| P12 | **Data-integrity synthetic check** (not just `/ready`) | `/ready` can't tell whether data is complete | Detect data loss/corruption | Scenario 1.2 |

## What these changes do NOT protect against

- **Logical corruption** (a bad migration or `DELETE`): replication copies the damage to DR within
  seconds. Point-in-time recovery is the defence (Scenario 1.2).
- **Account-level problems** (compromised credentials, account suspension): both regions are in the same
  AWS account.
- **Control-plane dependence during a regional event**: promotion and DNS changes still need AWS APIs to
  work in the DR region ("static stability", Scenario 1.3 question).
