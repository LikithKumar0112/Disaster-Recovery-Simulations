# Runbook v2: Mumbai outage with warm standby (SIM-1.3 re-test)

Replaces runbook v1 (scenario-1.1/runbook.md) now that Singapore runs a warm standby.
**What happens by itself:** Route 53 moves traffic to Singapore within ~2-3 min. Reads work.
**What needs you:** confirm, decide, **promote the replica** (writes come back), record.

Keep a terminal for each identity. Prefix notes with `date -u +%T`. Log everything in `incident-log.md`.

## 0. Before the injection (admin)

Start the synthetic monitor and the write generator (same settings as SIM-1.1):
`evidence/synthetic.csv` (every 30 s) and `evidence/writes.csv` (every 10 s), both via `api.octabyte-drlab.test`.

## 1. Inject (admin terminal)

```bash
cd /root/capstones/octabyte-assignment/phase-1/scenario-1.1/chaos
unset AWS_PROFILE
STOP_DB=no LOG_FILE=../../scenario-1.3/evidence/injection.log ./inject-region-outage.sh
```
`STOP_DB=no`: AWS can't stop a DB that has a read replica. The app goes to 0, so nothing can write to it.

## 2. Detect and watch (responder terminal)

```bash
export AWS_PROFILE=responder
NS=ns-62.awsdns-07.com
H=api.octabyte-drlab.test

# Which region is DNS sending people to? Repeat every ~30 s. Note the time it changes.
dig @$NS $H CNAME +noall +answer
```
Expected: Mumbai ALB → after ~90 s → Singapore ALB (`octabyte-dr-alb-…`).

## 3. Confirm (first 10 minutes)

```bash
T=$(dig +short @$NS $H CNAME | sed 's/\.$//'); echo "serving: $T"
curl -s -m 10 -w '\nHTTP %{http_code}\n' http://$T/ready                     # expect 200 (Singapore)
curl -s -m 10 -X POST -H 'Content-Type: application/json' \
  -d '{"name":"TRIAGE-WRITE"}' -w '\nHTTP %{http_code}\n' http://$T/api/items  # expect 500 (read-only)
aws ecs describe-services --region ap-south-1 --cluster octabyte-production-ecs-cluster \
  --services octabyte-production-app                                            # expect AccessDenied
aws rds describe-db-instances --region ap-southeast-1 --db-instance-identifier octabyte-dr-db \
  --query 'DBInstances[0].[DBInstanceStatus,ReadReplicaSourceDBInstanceIdentifier]' --output text
```
State now: **degraded, not down.** Customers can browse; checkout fails.

## 4. Record the replica's data BEFORE promoting (needed for RPO)

```bash
curl -s http://$T/api/items | python3 -c 'import json,sys; r=json.load(sys.stdin); m=max(r,key=lambda x:x["id"]); print(len(r),"rows; max id",m["id"],"at",m["created_at"])' \
  | tee ../evidence/replica-before-promotion.txt
```

## 5. Decide (write it in incident-log.md)

Promote when **all** are true:
- Mumbai unreachable for customers **and** its APIs fail (not just one check).
- No AWS ETA shorter than our RTO target (30 min).
- Singapore is serving reads and the replica looks current (step 4).

Promotion is **one-way**: the replica stops following Mumbai and can't be turned back.

## 6. Promote (responder)

```bash
date -u +%T
aws rds promote-read-replica --region ap-southeast-1 --db-instance-identifier octabyte-dr-db \
  --backup-retention-period 7
aws rds wait db-instance-available --region ap-southeast-1 --db-instance-identifier octabyte-dr-db
date -u +%T
```
Takes a few minutes; the instance restarts once, so Singapore may show a short blip.

## 7. Validate writes

```bash
curl -s -m 10 -X POST -H 'Content-Type: application/json' \
  -d '{"name":"POST-PROMOTION-WRITE"}' -w '\nHTTP %{http_code}\n' http://$T/api/items   # expect 201
```
New ids continue above Mumbai's (PostgreSQL pre-allocates sequence values, so a few seconds of lost
writes can't collide).

## 8. Fence and stop

- Mumbai can't be fenced through the API (you are denied there). Its ECS is at 0, so its health check
  stays failed and DNS stays on Singapore. **Record this as an open item.**
- Record the promotion time in the incident log. Do **not** run `restore-region.sh`.
- After the incident: make Singapore primary in code (`envs/dr` replica → standalone,
  `envs/dns` primary → Singapore) **before** Mumbai is touched again.

## Status updates

| When | Content |
|---|---|
| Within 15 min | SEV-1 → degraded: browsing works (auto-failover), checkout failing, deciding on promotion |
| After promotion | Checkout restored in Singapore, data loss = seconds (number after measurement) |
