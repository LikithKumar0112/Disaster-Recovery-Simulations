# Decision: fail over to Singapore or wait for Mumbai? (SIM-1.1)

Decision time: 09:48 UTC · Decided by: Likith Kumar (incident commander, authority from CTO)

## Facts at decision time

| Fact | Value | Source |
|---|---|---|
| Outage started | 08:46:50 UTC; 61 minutes ago | evidence/synthetic.csv |
| AWS ETA for ap-south-1 | None ("no ETA") | CTO page |
| Revenue impact | ~₹4.2 lakh/hour (3× at peak); ~₹4.3 lakh lost so far | spec 2.0 |
| Contract error budget (99.9%/month) | ~43 min; already exhausted | spec 1.1 |
| DR policy | RTO 4 h / RPO 1 h | spec 2.0 |
| Best data in Singapore | Snapshot copy, data as of 08:09:47.810 UTC | dependency-matrix.md row 5 |
| Data not in Singapore | ~221 orders (ids 59–279), 08:09:47 → 08:46:30 UTC (~37 min) | evidence/writes.csv |
| Blockers to rebuild | Terraform state, container image, DB credentials (all only in Mumbai) | dependency-matrix.md |

## Case for failing over now

- **No ETA from AWS.** Waiting is an open-ended bet; every hour costs ~₹4.2 lakh and the contractual
  error budget is already gone.
- **The rebuild is slow, so the clock matters.** Singapore is empty and three blockers must be solved
  first. If we wait an hour and Mumbai is still down, we start that rebuild with only ~2 h left of the
  4 h RTO.
- **Data loss is inside policy.** The gap is ~37 minutes (RPO policy: 1 h), and it is *recoverable later*:
  the Mumbai database was stopped, not destroyed, so the missing orders can be reconciled from it once
  the region returns.
- **Preparing is not committing.** Most of the work (Terraform, image, restoring the DB) does not affect
  customers. The irreversible step is the DNS switch, and that can still be held back if Mumbai recovers first.

## Case for waiting for AWS

- **Zero data loss if Mumbai returns quickly.** Failover makes ~221 orders temporarily missing and forces a
  reconciliation exercise.
- **Failback is expensive.** After failover, Singapore becomes the source of truth; returning to Mumbai is a
  planned migration (Scenario 1.4), not a toggle.
- **Split-brain risk.** If Mumbai recovers on its own while Singapore takes writes, there are two writable
  databases with diverging order IDs.
- **The DR path has never been tested.** A rushed rebuild with three known blockers could fail or take longer
  than the outage itself.

## Decision

**FAIL OVER to Singapore**, because there is no AWS ETA, the outage is already over an hour old with the
error budget exhausted, and the rebuild itself will take a significant part of the 4-hour RTO. Starting now
keeps us inside policy; waiting risks breaching RTO with no guarantee of recovery. The ~37-minute data gap is
within the 1-hour RPO and can be reconciled from the Mumbai database when the region returns.

Execution plan: (1) restore the ability to run Terraform without Mumbai, (2) get a container image into
Singapore, (3) restore the DB from `octabyte-prod-pre-incident-20261216-0809` and handle credentials,
(4) rebuild the app tier from code, (5) validate, (6) switch DNS, (7) measure RTO/RPO.

## What would make me reverse this decision

- **AWS announces ap-south-1 recovery with a credible ETA shorter than our remaining rebuild time** (and
  before the DNS switch): stop, keep Singapore built but idle, and let Mumbai serve with zero data loss.
- **The Singapore snapshot copy turns out to be unusable** (corrupt, wrong data, cannot be restored): there
  is no other recovery point outside Mumbai, so waiting becomes the only option.
- **The rebuild hits a blocker we cannot solve within the RTO** (e.g. a service quota in ap-southeast-1):
  reassess and escalate.
- **The data gap is larger than measured** once the restored DB is checked (e.g. the snapshot is older than
  expected), pushing RPO past 1 h: escalate to the CTO before switching traffic.

## Conditions I am accepting

- **~37 minutes of orders (~221, ids 59–279) are missing in Singapore** until reconciled from the Mumbai DB.
  The exact number is confirmed after the restore with `max(id)` / `max(created_at)`.
- **Split-brain risk.** Mumbai must be **fenced before it can recover**: the moment ap-south-1 is reachable,
  keep the ECS service at 0, keep RDS stopped or lock its security group, and never point DNS back
  automatically. AWS restarts a stopped RDS instance after 7 days on its own; that date is a hard deadline
  for fencing.
- **Failback is a separate, planned operation** (Scenario 1.4), not part of this incident.
- **Shortcuts taken to restore Terraform** (state handling) will be documented with what they cost
  (locking, drift, orphaned resources) and cleaned up after the incident.
