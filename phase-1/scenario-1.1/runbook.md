> ⚠️ **SUPERSEDED** by [`../scenario-1.3/runbook-v2.md`](../scenario-1.3/runbook-v2.md) (warm standby, automatic DNS failover).
> Kept as the SIM-1.1 record. Do not use it during an incident: in the SIM-1.3 re-test following this page by
> mistake cost ~10 minutes.

# Runbook: regional failover, Mumbai (ap-south-1) → Singapore (ap-southeast-1)

Version 1, corrected after SIM-1.1 (2026-12-16). Replaces the original one-liner
"Infra is fully Terraformed, so just re-apply in the DR region", which is wrong (see `rca.md`).

```
Title:          Primary region (ap-south-1) unavailable: fail over to ap-southeast-1
Last tested:    2026-12-16 (SIM-1.1, simulated). RTO 1 h 44 min 30 s, RPO 36 min 50 s
```

## Severity guide

| SEV-1 | Storefront fully down (reads and writes fail) **and** ap-south-1 APIs fail while other regions work |
|---|---|
| SEV-2 | Partial impact (one AZ, elevated errors) with the region's APIs still reachable; fix in place, do not fail over |

## Symptoms

- Synthetic monitor: `/ready` fails (503, then possibly timeouts).
- Email page: CloudWatch alarm `octabyte-production-alb-5xx-rate`.
- AWS CLI calls to ap-south-1 fail; ap-southeast-1 calls work.

## Before you start

```bash
export AWS_PROFILE=responder            # the incident identity
aws sts get-caller-identity             # must show octabyte-assignment-incident-responder
date -u                                 # write it in incident-log.md; prefix every command with date -u +%T
```

Post status update #1 within 15 minutes and every 30 minutes after (`status-updates.md`).

## Triage: first 3 checks (target: 15 minutes)

| # | Check | Command | Expected in a regional outage |
|---|---|---|---|
| 1 | Customer view (DNS) | `dig @ns-62.awsdns-07.com api.octabyte-drlab.test CNAME +noall +answer` | Answers; still points at the Mumbai ALB |
| 2 | Customer view (HTTP) | `curl -s -m 10 -w '\nHTTP %{http_code}\n' http://<alb-from-check-1>/ready` | 503 or timeout |
| 3 | Region vs app | `aws ecs describe-services --region ap-south-1 --cluster octabyte-production-ecs-cluster --services octabyte-production-app` then `aws ecs list-clusters --region ap-southeast-1` | Mumbai call fails, Singapore call works → region impaired |

Then run the dependency inventory: `./dependency-checks.sh` (output in `evidence/`), and fill in
`dependency-matrix.md`.

## Decision

Fail over when the outage is confirmed regional **and** AWS gives no ETA shorter than the rebuild time
(~45 min with this runbook). Record the case for and against in `decision.md`. Stop before the DNS switch
if AWS recovers first.

## Mitigation (in order, each with a rollback)

> All paths are relative to the repository root. Run as `responder`.

### 1. Make Terraform work without Mumbai (~3 min)

The DR state normally lives in `s3://octabyte-tfstate` (ap-south-1) and is unreachable.

```bash
B=octabyte-tfstate-apse1-897545289989
aws s3api create-bucket --bucket $B --region ap-southeast-1 \
  --create-bucket-configuration LocationConstraint=ap-southeast-1
aws s3api put-bucket-versioning --bucket $B --region ap-southeast-1 \
  --versioning-configuration Status=Enabled
# edit Terraform/envs/dr/backend.tf: bucket = $B, region = ap-southeast-1
cd Terraform/envs/dr
terraform init -reconfigure
terraform state push <most recent DR state copy outside ap-south-1>
terraform plan          # must succeed before continuing
```
Pitfall: `envs/dr/terraform.tfstate.pre-s3-migration` is **0 bytes**. Use the backup in `/root/tfstate-backups/`.
Rollback: switch `backend.tf` back; nothing in AWS has changed yet.

### 2. Put the container image in Singapore (~1 min)

```bash
REPO=897545289989.dkr.ecr.ap-southeast-1.amazonaws.com/octabyte-assignment-dr
mkdir -p /tmp/build && git archive <prod-commit> app | tar -x -C /tmp/build
docker build -t $REPO:dr /tmp/build/app
aws ecr get-login-password --region ap-southeast-1 | docker login --username AWS --password-stdin ${REPO%%/*}
docker push $REPO:dr
docker run --rm -d -p 127.0.0.1:18000:8000 --name smoke $REPO:dr && sleep 4 \
  && curl -s localhost:18000/health && docker rm -f smoke      # expect {"status":"ok"}
```
Use the commit production runs (the Mumbai image tag), not the latest commit.
Rollback: not needed (adds an image only).

### 3. Pick the right snapshot

```bash
aws rds describe-db-snapshots --region ap-southeast-1 --snapshot-type manual \
  --query 'DBSnapshots[].[DBSnapshotIdentifier,OriginalSnapshotCreateTime]' --output table
```
Use the newest **production** snapshot (`octabyte-prod-…`). Ignore `octabyte-dr-*` snapshots (DR test data).
Read `OriginalSnapshotCreateTime`, not `SnapshotCreateTime` (that is the time of the copy).

### 4. Rebuild the app tier from code (~15 min, mostly the RDS restore)

In `Terraform/envs/dr/terraform.tfvars`:
```hcl
dr_app_stack_enabled   = true
db_snapshot_identifier = "<snapshot from step 3>"
```
```bash
terraform plan -out=rebuild.tfplan   # check: all creates in ap-southeast-1, RDS restores the snapshot
terraform apply rebuild.tfplan
aws ecs wait services-stable --region ap-southeast-1 --cluster octabyte-dr-ecs-cluster --services octabyte-dr-app
```
Credentials: the RDS module uses an RDS-managed master password, so the restore creates a new secret in
Singapore automatically and ECS reads it.
Rollback: set `dr_app_stack_enabled = false` and apply.

### 5. Validate before moving traffic

Define the criteria first (`validation.md`: H1-H6), then check them against the DR ALB:
```bash
ALB=$(terraform output -raw alb_url)
curl -s $ALB/ready                       # 200
curl -s $ALB/api/items | head -c 300     # restored rows; note max(id) and max(created_at) for RPO
```
**Record `max(id)` and `max(created_at)` before any test write.**

### 6. Move the ID sequence clear of the lost range

Restored PostgreSQL sequences resume ahead of the last row, colliding with orders that exist only in
Mumbai. Before traffic arrives, via ECS Exec into the DR task:
```sql
SELECT setval(pg_get_serial_sequence('items','id'), 999999, true);   -- next id = 1,000,000
```
Delete any test rows written during validation first.
Rollback: not needed; it only moves the counter forward.

### 7. Switch DNS (~1 min + TTL)

`envs/dns` state is also in ap-south-1, so change the record with the API:
```bash
aws route53 change-resource-record-sets --hosted-zone-id Z05160452TVCRLHPWGEY6 --change-batch '{
  "Changes":[{"Action":"UPSERT","ResourceRecordSet":{"Name":"api.octabyte-drlab.test.","Type":"CNAME",
  "TTL":300,"ResourceRecords":[{"Value":"<dr-alb-dns-name>"}]}}]}'
aws route53 wait resource-record-sets-changed --id <change-id>
```
Clients switch only when their cached answer expires (up to the TTL, 300 s).
Rollback: UPSERT the Mumbai ALB back (only if Mumbai is healthy and nothing has written to Singapore).

## Validation (explicit criteria)

| Criterion | Pass |
|---|---|
| `/ready` via DNS | 200 |
| Read path | Restored rows present |
| Write path | `POST /api/items` → 201, id ≥ 1,000,000 |
| Latency | p95 < 1 s (20 checks) |
| Error rate | 0 failures after the switch |
| Targets | All healthy |

## After recovery (do not skip)

1. **Fence Mumbai** as soon as it is reachable: ECS desired 0 and autoscaling 0/0, block the RDS security
   group. AWS restarts a stopped RDS instance after 7 days.
2. Fix `envs/dns` in code so it points at Singapore. **Do not run `terraform apply` in `envs/dns` before
   this: it would move traffic back to Mumbai.**
3. Retire the stale state copy in `s3://octabyte-tfstate/dr/`.
4. Reconcile lost orders from the Mumbai DB (re-insert with original ids).
5. Measure RTO/RPO from `evidence/synthetic.csv` and `evidence/writes.csv` (`rto-rpo.md`).

## Escalation

| When | Who |
|---|---|
| Immediately on SEV-1 | CTO (failover authority) |
| Failover decision taken | CTO + finance (data-loss window) |
| RTO at risk (no service at 3 h) | CTO, AWS Support (Business/Enterprise case) |

## Known pitfalls (all hit in SIM-1.1)

- Terraform state for DR and DNS lives in the failed region.
- The local "pre-migration" state file is empty.
- The DR container registry is empty unless replication is configured.
- The RDS module needs `snapshot_identifier`; without it you get an empty database.
- Three snapshots exist in Singapore; only `octabyte-prod-*` is production data.
- Restored sequences collide with lost ids.
- Long commands break when pasted; use variables and short lines.
