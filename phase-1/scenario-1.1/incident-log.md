# Incident log: Scenario 1.1, single-region environment failure (simulated)

> Self-built simulation lab, not a production incident.

```
Incident:  SIM-1.1 - Mumbai (ap-south-1) regional outage     Severity: SEV-1
Commander: Likith Kumar                                       Start (detected): 2026-12-16 08:46:50 UTC (14:16:50 IST)
Identity:  AWS_PROFILE=responder (from injection onwards)
```

| Key marker | Value (UTC) | Source |
|---|---|---|
| T_snapshot | 2026-12-16 08:09:47.810 | Mumbai snapshot `octabyte-prod-pre-incident-20261216-0809` |
| T_inject | 2026-12-16 08:46:30 | chaos/injection.log |
| T_last_write | 2026-12-16 08:46:30.343 (id 279) | evidence/writes.csv, last `ok=True` row |
| T_detect | 2026-12-16 08:46:50 | evidence/synthetic.csv, first failed check (503) |
| Page | ~08:47, CloudWatch alarm `octabyte-production-alb-5xx-rate` (email) | alert email |

Rule: every action is preceded by a written HYPOTHESIS or DECISION.

| Time (UTC) | Who | Event / Observation / Action | Evidence link |
|---|---|---|---|
| 2026-12-16 08:08:50 | setup | Synthetic monitor started (`/ready`, 30 s) | evidence/synthetic.csv |
| 2026-12-16 08:09:28 | setup | 50 seed records written (ids 8-57) | evidence/seed.csv |
| 2026-12-16 08:09:40 | setup | Write generator started (10 s) | evidence/writes.csv |
| 2026-12-16 08:09:47 | setup | T_snapshot: manual snapshot of Mumbai RDS | setup/04-pre-injection-baseline-2026-12-16.md |
| 2026-12-16 08:16:04 | setup | Snapshot copy available in ap-southeast-1 | setup/04-pre-injection-baseline-2026-12-16.md |
| 2026-12-16 08:46:30 | admin | Fault injected (`chaos/inject-region-outage.sh`): ECS 0, RDS stop, region deny on responder | chaos/injection.log |
| 2026-12-16 08:46:30 | monitor | Last successful write: id 279 (T_last_write) | evidence/writes.csv |
| 2026-12-16 08:46:40 | monitor | First failed write: HTTP 500 | evidence/writes.csv |
| 2026-12-16 08:46:50 | monitor | First failed synthetic check: HTTP 503 (T_detect) | evidence/synthetic.csv |
| ~08:47 | alerting | Email page: `octabyte-production-alb-5xx-rate` | evidence/alert-email.png |
| before 09:12 (time not recorded) | me | Switched to `AWS_PROFILE=responder`. HYPOTHESIS: the outage is a regional impairment of ap-south-1, not an application bug. If true, AWS API calls to ap-south-1 will fail while ap-southeast-1 answers normally. | |
| before 09:12 (time not recorded) | me | RAN: `aws ecs describe-services --region ap-south-1 ...` → RESULT: AccessDeniedException (explicit deny). Mumbai control plane unreachable for us. | |
| before 09:12 (time not recorded) | me | RAN: `aws rds describe-db-instances --region ap-southeast-1` → RESULT: `[]`. Singapore API healthy, but no database exists there. | |
| before 09:12 (time not recorded) | me | DECISION: treat as regional impairment (Mumbai APIs fail, Singapore APIs work, AWS Health reports ap-south-1 errors per CTO). Severity SEV-1: full storefront outage, ~₹4.2 lakh/hour. Next: confirm customer impact from outside AWS. | |
| 09:12 | me | Status update #1 posted (SEV-1, investigating). Next update due 09:42. | status-updates.md |
| 09:21 | me | HYPOTHESIS: customers cannot use the API and are seeing "This site can't be reached". DNS will still answer since it is a global service, but HTTP will fail. | |
| 09:21:42 | me | RAN: `dig @ns-62.awsdns-07.com api.octabyte-drlab.test` → RESULT: CNAME to Mumbai ALB, TTL 300. DNS healthy; customers still routed to Mumbai. | evidence/triage-outside.txt |
| 09:21:42 | me | RAN: `curl GET /ready` → RESULT: HTTP 503 in 0.40 s. ALB alive, no healthy targets behind it. | evidence/triage-outside.txt |
| 09:21:42 | me | RAN: `curl POST /api/items` → failed: command broken by line-wrap when pasted (operator error, no system impact). | evidence/triage-outside.txt |
| 09:24:00 | me | RAN: `curl POST /api/items` (re-run) → RESULT: HTTP 503. Write path down. | evidence/triage-outside.txt |
| 09:24 | me | CONFIRMED: customer-facing outage of reads and writes since 08:46:50. Triage took ~37 min against a 15 min target. | |
| 09:42 | me | MISSED: status update #2 not posted on time (was due 09:42). | |
| 09:44 | me | HYPOTHESIS: the runbook's "just re-apply in the DR region" is optimistic; several dependencies have no usable copy in Singapore. | |
| 09:44:07 | me | RAN: `./dependency-checks.sh` (9 checks) → RESULT: usable in Singapore: DB snapshot (08:09:47.810), DNS, DR VPC. Missing/unreachable: Terraform state, container image, secrets, ECS, IAM task roles. | evidence/dependency-checks.txt, dependency-matrix.md |
| 09:44:21 | me | FINDING: `terraform plan` in envs/dr fails with 403 on `dr/terraform.tfstate`: the DR environment's state lives in the failed region. Terraform cannot run. **Blocker #1.** | evidence/dependency-checks.txt |
| 09:48 | me | DECISION: **fail over to Singapore.** No AWS ETA, outage 61 min with error budget exhausted, rebuild needs a large part of the 4 h RTO. Accepting ~37 min / ~221 orders data gap (within 1 h RPO, reconcilable from Mumbai DB later) and the duty to fence Mumbai. Decision drafted with mentor assistance (hint level 3). | decision.md |
| 09:50 | me | DECISION: restore Terraform via option B: seed a new Singapore state bucket from the most recent copy of DR state held outside Mumbai. Accepting: no lock against the real (Mumbai) state, two diverging state copies, stale entries for resources torn down this morning. | |
| 09:51:24 | me | FINDING: the expected local copy `envs/dr/terraform.tfstate.pre-s3-migration` is **0 bytes**: Terraform empties the local file after `init -migrate-state`. Only usable copy: manual pre-migration backup `/root/tfstate-backups/dr-pre-s3-migration-20261216T073252Z.tfstate` (serial 97, 64 resources). | |
| 09:51:38 | me | MANUAL STEP (CLI): created bucket `octabyte-tfstate-apse1-897545289989` in ap-southeast-1 (versioning on, public access blocked, tag CreatedBy=incident-SIM-1.1-manual). | |
| 09:51:54 | me | CHANGED `Terraform/envs/dr/backend.tf` to the Singapore bucket; `terraform init -reconfigure`. | Terraform/envs/dr/backend.tf |
| 09:51:58 | me | RAN: `terraform state push` of the backup → state in Singapore: 64 resources. | |
| 09:52:15 | me | RAN: `terraform plan` (envs/dr) → **succeeds**. Refresh detected app tier already gone; 1 stale SNS subscription to clean up. **Blocker #1 (Terraform state) resolved.** | |
| 09:55 | me | HYPOTHESIS: the image can be rebuilt from Git (outside both regions). Production runs tag `1308051`; `app/` is unchanged since that commit, so a rebuild from it gives the same application version. | |
| 09:55:16 | me | RAN: `git archive 1308051 app` → `docker build` → push to Singapore ECR `octabyte-assignment-dr:dr` and `:1308051` (digest `sha256:bea00c11…`). Pushed 09:55:53. Risk noted: transitive Python deps are not pinned, so the image is not byte-identical to Mumbai's. | |
| 09:56:03 | me | RAN: local smoke test of the image → `/health` 200; `/ready` fails as expected (no DB). **Blocker #2 (container image) resolved.** | |
| 09:56 | me | FINDING: the RDS module always creates an EMPTY database; it cannot restore a snapshot. Also found: `manage_master_user_password = true` means RDS will create a new managed secret in Singapore on restore, which resolves blocker #3 (credentials). | |
| 09:56 | me | CHANGED (code): `modules/rds` gained optional `snapshot_identifier` (default null); `envs/dr` sets `db_snapshot_identifier = octabyte-prod-pre-incident-20261216-0809` and `dr_app_stack_enabled = true`. Verified snapshot matches module defaults (user `appadmin`, PG 16.15, db `mydatabase`, Singapore KMS key). | Terraform/modules/rds, Terraform/envs/dr |
| 09:56:39 | me | RAN: `terraform plan` → 34 create (all ap-southeast-1 or global IAM), 1 replace (stale SNS subscription). RDS restores from the production snapshot, private, single-AZ. | |
| 09:59:37 | me | RAN: `terraform apply incident-rebuild.tfplan` (rebuild app tier in Singapore). | |
| 10:12:32 | me | Apply complete: 35 added, 1 destroyed. RDS restore took 12 m 36 s. | |
| 10:13:13 | me | DR ECS service steady (1/1 task), target registered. | |
| 10:13 | me | DECISION: validate the DR stack directly on its ALB **before** switching DNS, against criteria H1-H6 defined in advance. | validation.md |
| 10:13:27 | me | RAN: validation H1-H6 → **all pass** (`/ready` 200, 58 rows restored, write 201, p95 519 ms, 0/20 errors, target healthy). | evidence/dr-validation.txt |
| 10:13:27 | me | MEASURED: restored `max(id)=58`, `max(created_at)=08:09:40.508`. **RPO = 36 min 49.835 s** (T_last_write 08:46:30.343 − 08:09:40.508). **221 orders lost (ids 59-279).** Within 1 h RPO policy. | evidence/dr-restored-items.json, evidence/writes.csv |
| 10:13:36 | me | FINDING: first DR write received `id=74` (sequence jumped past 58). ids 59-279 now collide between Mumbai and Singapore; `id=74` already duplicated. | validation.md |
| 10:30 | me | DECISION: before any customer traffic reaches Singapore, delete the validation row (id 74) and move the sequence to 1,000,000 so new DR orders cannot collide with the lost Mumbai ids 59-279. | validation.md |
| 10:30:37 | me | RAN (ECS Exec into DR task): delete id 74, `setval(items_id_seq, 999999)`. Result: 58 rows, next id 1,000,000. | validation.md |
| 10:30:49 | me | FINDING: `envs/dns` Terraform also blocked (state `dns/terraform.tfstate` in ap-south-1, 403). | |
| 10:31:04 | me | MANUAL STEP (CLI): Route 53 UPSERT `api.octabyte-drlab.test` CNAME → Singapore ALB, TTL 300 (change `C0720460116716341JSZJ`). Code now out of sync with reality. | |
| 10:31:36 | me | Route 53 change INSYNC; all 4 authoritative name servers return the Singapore ALB. | |
| 10:31:20 | monitor | **First successful synthetic check via Singapore** (its cached Mumbai answer had expired). **Service restored.** | evidence/synthetic.csv |
| 10:31:50 | monitor | First successful write via Singapore, id 1000000 (sequence fix confirmed). | evidence/writes.csv |
| 10:32 | me | MEASURED: **RTO 1 h 44 min 30 s** (synthetic), **RPO 36 min 49.835 s**, 221 orders lost. Both within policy (4 h / 1 h). | rto-rpo.md |
| 10:32 | me | OPEN: Mumbai is NOT fenced (unreachable). Must be fenced as soon as ap-south-1 is reachable, before anything restarts there; AWS auto-starts the stopped RDS on ~2026-12-23. | decision.md |
| 11:08:21 | admin | SIMULATION END: removed `SimulateRegionOutage` from the responder role only. `restore-region.sh` deliberately NOT used: it would restart Mumbai RDS + ECS (split brain). | chaos/injection.log |
| 11:08:28 | me | FENCING CHECK (Mumbai reachable again): ECS desired/running 0/0, autoscaling 0/0, RDS `stopped` (deletion protection on), ALB 503. Mumbai cannot accept writes. Note: first ECS call still AccessDenied for a few seconds (IAM eventual consistency). | |
| 11:08 | me | FIXED: `envs/dns` now points at the Singapore ALB in code; plan = No changes. A routine apply can no longer fail traffic back to Mumbai. | Terraform/envs/dns/terraform.tfvars |
| 11:09:16 | me | RETIRED: stale `dr/terraform.tfstate` in the Mumbai bucket renamed to `…STALE-before-SIM-1.1-do-not-use` (versioned, recoverable). DR plan on Singapore state: No changes. | |
| 11:09:44 | me | Generators stopped. Since recovery: 77 health checks, 228 writes, **0 failures**. | evidence/synthetic.csv, evidence/writes.csv |
| 11:10 | me | DEFERRED: reconciliation of the 221 lost orders to the planned failback (Scenario 1.4); starting Mumbai RDS now would create a second live database. OPEN RISK: AWS auto-starts the stopped Mumbai RDS ~2026-12-23 08:46 UTC. | rca.md |
