# ADR-001: DR strategy for ShopKart (Mumbai primary, Singapore DR)

- **Status:** Accepted and implemented (2026-12-16). Measured in the re-test: read RTO 2 min 30 s, write RTO
  21 min 30 s, RPO 0 s (see [`README.md`](README.md))
- **Context source:** Scenario 1.1 measured RTO 1 h 44 min 30 s / RPO 36 min 50 s. Board target: **RTO 30 min /
  RPO 5 min**, DR budget ≈ ₹8,000/month.

## Context

Scenario 1.1 showed that recovery time went to (1) finding out what existed in DR (58 min), (2) restoring the
database from a snapshot (13 min) and (3) manual work around state, image, secret and DNS that lived only in
Mumbai. Data loss came from the only DR copy being a manual snapshot.

## Options

| | Backup & restore | Pilot light | Warm standby | Active-active |
|---|---|---|---|---|
| What runs in DR | Nothing; backups replicated | DB replica only | DB replica + ALB + 1 app task | Full stack, both regions serve |
| Expected RTO | 30-60 min (restore ~13 min + rebuild) | 15-25 min (promote + build ALB/app) | **5-15 min** (promote + DNS already automatic) | ~1 min |
| Expected RPO | Minutes (replicated transaction logs; to be measured) | Seconds (replica lag) | **Seconds** | ~0 |
| Cost / month (lab) | ≈ $3 | ≈ $25 | **≈ $65** | ≥ $210 |
| Complexity | Low, but recovery is a long manual procedure | Medium | Medium | High: multi-writer data, conflict handling, app changes |
| Main failure modes | Untested restore; slow under pressure (1.1) | ALB/app build fails during the incident | Standby drifts from primary; split brain if promotion is careless | Write conflicts; global outage from a bad deploy to both |
| Meets 30 min / 5 min? | Borderline RTO; RPO depends on log shipping | Yes, small margin | **Yes, comfortable margin** | Yes, far beyond need |

RTO/RPO values are design estimates; the chosen option is measured by re-running the 1.1 failure.

## Decision

**Warm standby.**
- A cross-region **read replica** keeps RPO in seconds and turns the 13-minute restore into a ~5-minute promotion.
- A **pre-built DR app tier** (ALB + 1 task, reading from the replica) is validated continuously by a health
  check, so failover never depends on building infrastructure during the incident.
- **Route 53 failover routing** moves traffic automatically when the Mumbai health check fails.
- **Database promotion stays human-approved** (see below).
- Cost ≈ ₹5,750/month: inside the ceiling. Active-active would need a multi-writer database and app changes
  for a benefit the business didn't ask for.

### Why the database promotion is manual

DNS failover is safe to automate: if it fires wrongly, traffic returns when the primary recovers. Promotion is
not: a promoted replica can't be demoted, and if the primary is only *unreachable from the health checkers*
(network partition) both databases accept writes (split brain). A human confirms the primary is really down
(the 1.1 triage), approves, and fences it. Until then Singapore serves **reads** and writes fail: degraded,
not down.

## Consequences

Changes required (each fixes a 1.1 finding):

| Change | 1.1 finding |
|---|---|
| DR + DNS Terraform state in a Singapore bucket (`use_lockfile`); production state stays in Mumbai | State in the failed region |
| Separate root modules per region (kept); cross-region values passed as variables, **not** `terraform_remote_state` | Remote state of the failed region would block the DR plan |
| ECR replication Mumbai → Singapore (+ re-push current tag: replication only copies new pushes) | No image in DR |
| DB master password moves from RDS-managed to a **self-managed secret with a Singapore replica** | RDS does not support read replicas when RDS manages the master password; secret existed only in Mumbai |
| Cross-region read replica of the Mumbai RDS | Manual snapshot was the only DR data |
| Uploads bucket with S3 cross-region replication | (spec requirement; used in 1.2) |
| Route 53 failover records + health check on Mumbai `/ready` | Manual DNS change, TTL 300 |
| No custom AMIs (Fargate): nothing to copy | (spec requirement) |

Accepted trade-offs:
- ~₹5,750/month standing cost (lab: torn down between exercises).
- Replication does **not** protect against logical corruption: a bad `DELETE` reaches the replica in seconds.
  Point-in-time recovery (Scenario 1.2) is the defence.
- Promotion and scaling still call AWS control-plane APIs in Singapore. Static stability is partial: the DR
  app tier is already running, so the only control-plane call on the critical path is the promotion.

## Alternative considered for the database: cross-region automated backup replication

Cheaper (≈ $2/month) and simpler, but recovery is still a restore (≈ 13 min measured in 1.1) and RPO depends on
how often transaction logs are copied. Kept as a fallback idea, not chosen.

## Implementation note: Terraform state and locking (done 2026-12-16)

| Root module | State bucket | Region |
|---|---|---|
| `envs/production` | `octabyte-tfstate` | ap-south-1 |
| `envs/shared` (IAM, budgets, the DR state bucket) | `octabyte-tfstate` | ap-south-1 |
| `envs/dr` | `octabyte-tfstate-apse1-897545289989` | ap-southeast-1 |
| `envs/dns` | `octabyte-tfstate-apse1-897545289989` | ap-southeast-1 |

- DNS state sits with DR: during a Mumbai outage the DR side is the one that must still be able to change DNS.
  (With Route 53 failover routing, no DNS apply should be needed during a failover at all.)
- Old Mumbai copies are renamed `…STALE-…-do-not-use` (versioned, recoverable), not deleted.
- The Singapore bucket was created by hand during SIM-1.1; it is now imported into `envs/shared` with
  `prevent_destroy`, versioning, encryption, public-access block and a 90-day expiry for old state versions.

**Locking: S3 native (`use_lockfile`) vs DynamoDB.** Chosen: `use_lockfile`.
- DynamoDB locking needs a table, and that table is a regional dependency of its own: a Mumbai lock table
  would have blocked the DR state exactly like the Mumbai bucket did. Using it correctly means one table per
  region, and one more thing to replicate, secure and pay for.
- `use_lockfile` writes a `.tflock` object next to the state with an S3 conditional write, so the lock is
  always in the same bucket (and region) as the state it protects. Fewer moving parts.
- DynamoDB-based locking is deprecated in recent Terraform versions; `use_lockfile` needs Terraform ≥ 1.10.

**Provider aliases vs separate root modules: separate roots (kept).** Each region can be planned and applied
on its own, the blast radius of an apply is one region, and a broken primary can't block a DR apply. Values
that cross regions (e.g. the source DB ARN for the replica, both ALB names for DNS) are passed as variables
rather than read with `terraform_remote_state`, which would make DR depend on Mumbai's state again. Provider
aliases are used only where one resource needs two regions (the DR state bucket in `envs/shared`).
