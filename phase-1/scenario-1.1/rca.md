# RCA: SIM-1.1, Mumbai (ap-south-1) regional outage (blameless postmortem)

> Self-built simulation lab, not a production incident. Fault injected deliberately on 2026-12-16
> (`chaos/inject-region-outage.sh`, assignment pack 9.1).

## Summary

At 08:46 UTC the whole storefront became unavailable when the Mumbai region (ap-south-1) was made
unreachable. The team failed over to Singapore (ap-southeast-1) by rebuilding the application from code
and restoring a database snapshot. Service was restored at 10:31 UTC, after **1 h 44 min 30 s**, with
**36 min 49.835 s of order data (221 orders)** missing from the restored database.

## Impact

| Item | Value |
|---|---|
| Customers affected | All. Browsing and checkout failed (HTTP 503) |
| Duration (RTO, measured) | 1 h 44 min 30 s (08:46:50 → 10:31:20 UTC) |
| Requests failed | 209 consecutive synthetic checks; 631 write attempts (writes.csv, 08:46:40 → 10:31:40) |
| Revenue estimate | ~₹7.3 lakh (1.74 h × ₹4.2 lakh/h; off-peak rate) |
| Error budget (99.9 %/month ≈ 43 min) | 104.5 min consumed = **243 %** of the monthly budget |
| Data loss (RPO, measured) | 36 min 49.835 s; **221 orders, ids 59-279** (08:09:50 → 08:46:30 UTC) |
| Policy (RTO 4 h / RPO 1 h) | Not breached |
| Board target for 1.3 (RTO 30 min / RPO 5 min) | **Both missed** |

## Timeline (UTC, 2026-12-16)

| Time | Event |
|---|---|
| 08:09:47 | Last pre-incident snapshot of Mumbai RDS (copied to Singapore by 08:16) |
| 08:46:30 | Fault injected: ECS to 0, RDS stopped, responder denied all ap-south-1 actions |
| 08:46:50 | **Detected**: first failed synthetic check (503) |
| ~08:47 | Paged: CloudWatch alarm `octabyte-production-alb-5xx-rate` (email) |
| 09:12 | Status update #1 (SEV-1) |
| 09:24 | Customer impact confirmed from outside AWS (reads and writes fail) |
| 09:44 | Dependency inventory complete; Terraform cannot run (state in ap-south-1) |
| 09:48 | **Decision: fail over** to Singapore |
| 09:52 | Terraform working again (state seeded into a new Singapore bucket) |
| 09:56 | Image rebuilt from Git and pushed to Singapore ECR |
| 09:59-10:12 | App tier rebuilt from code; RDS restored from snapshot (12 m 36 s) |
| 10:13 | Validation H1-H6 passed against the DR load balancer |
| 10:30 | ID sequence moved to 1,000,000 to avoid collisions with lost orders |
| 10:31:04 | DNS switched to Singapore (manually; DNS Terraform also blocked) |
| 10:31:20 | **Recovered**: first successful synthetic check via Singapore |
| 10:31:50 | Writes flowing again (id 1000000) |

Full detail: [`incident-log.md`](incident-log.md). Time breakdown: [`rto-rpo.md`](notes/rto-rpo.md).

## Root cause and contributing factors

**Trigger:** the primary region became unavailable (simulated). The trigger is outside our control; the
interesting question is why recovery took 1 h 44 min and lost 37 minutes of orders.

**Latent conditions** (each one existed long before the incident):

1. **Every Terraform state file lived in the primary region.** Production, DR, DNS and shared state were
   all in `s3://octabyte-tfstate` (ap-south-1). The DR environment could not be planned or applied
   during the outage it exists for.
2. **The container image existed only in the Mumbai ECR.** No replication was configured.
3. **The RDS module could only create an empty database.** It had no way to restore a snapshot, so
   "just re-apply" would have produced a working site with no data.
4. **No DR data path was designed.** The only usable recovery point in Singapore was a manual snapshot
   taken as part of the exercise setup. Automated backups were not replicated. Without that manual copy
   there would have been **no production data at all** outside Mumbai.
5. **The DR region was empty and the runbook was untested.** "Infra is fully Terraformed, just re-apply"
   had never been tried in a second region.
6. **DNS was managed by Terraform with state in the failed region**, and the record TTL (300 s) had never
   been reviewed for failover.
7. **Hand-made resources (ClickOps) existed alongside Terraform.** Found during preparation: two manually
   created RDS instances blocked a Terraform operation. The same drift class appeared again during the
   incident, when DNS had to be changed outside Terraform.

### Five whys (on the longest part of the outage)

1. Why did recovery take 1 h 44 min? Over half the time (58 min) went on triage and finding out what was
   missing in Singapore, and 13 min on the database restore.
2. Why did inventory take so long? Nobody knew which dependencies had a copy in Singapore; it had to be
   discovered under pressure.
3. Why was that unknown? The DR design had never been written down or tested end to end.
4. Why was it never tested? The runbook's claim ("fully Terraformed") was taken as proof of recoverability.
5. Why was that accepted? There was no DR test schedule and no owner for DR readiness.

## Detection

- **How we found out:** the synthetic monitor failed within 20 s; the ALB 5xx alarm emailed within about a minute.
- **How we should have found out:** the same, but the page should have stayed open.
- **Time to detect:** 20 s (synthetic), ~1 min (page).
- **Finding (from the alarm email, found after the incident):** the alarm went back to **OK at 08:55:57**, nine
  minutes into an outage that lasted 1 h 44 min. With no healthy targets the ALB stopped publishing the
  5xx-rate datapoints, and the alarm treats missing data as *not breaching*. An alarm that clears itself
  while the site is down is worse than no alarm. Fix: alarm on `HealthyHostCount < 1` and on the external
  synthetic check, and treat missing data as breaching for availability alarms.
  (`evidence/screenshots/01-alarm-5xx-mumbai.png`, `02-alarm-email-ok-0855.png`)

## Response

**What went well**
- Detection was fast and came from outside AWS.
- A responder identity with no access to the primary region made the simulation realistic.
- The DR stack was validated against pre-defined criteria **before** DNS was switched.
- The ID-sequence collision was caught before customer traffic arrived in Singapore.
- The Terraform code itself was reusable in a second region once state, image and data were solved.

**What went badly**
- Triage took ~37 min against a 15 min target; inventory took another 20.
- Status update #2 was late (due 09:42) and some early actions have no recorded time.
- A pasted command broke because of line wrapping and had to be re-run.
- Three infrastructure changes had to be made by hand: state bucket, DNS record, DB sequence.

**Where we got lucky**
- The production snapshot copy in Singapore existed only because the exercise required one.
- The DR Terraform state could be recovered only from a backup taken out of habit the day before.
  The "local copy" that was expected to exist was **0 bytes**: Terraform empties the local file after
  `init -migrate-state`.
- The monitor's DNS cache expired 16 s after the record change. A client that had just refreshed would
  have stayed on the dead region for up to 5 more minutes.

## What we gave up to get Terraform running again

The DR state was seeded from a pre-incident backup into a new Singapore bucket. That cost:

- **No lock against the original state.** Anyone running Terraform against the old Mumbai copy once the
  region returns would be working from a different state and could undo the rebuild.
- **Two diverging state copies.** `s3://octabyte-tfstate/dr/terraform.tfstate` (Mumbai) is now stale and
  must be retired, not merged.
- **A manually created bucket** (`octabyte-tfstate-apse1-…`) that is not managed by any code.
- **DNS drift.** The `envs/dns` state still says the record points to Mumbai. **A routine
  `terraform apply` in `envs/dns` after Mumbai recovers would silently fail traffic back to the dead
  region.** This has to be fixed in code before anyone runs it.

## Answers to the assignment questions

### 1. What is the difference between having backups and having disaster recovery?

A backup is a copy of the data. Disaster recovery is the proven ability to run the whole service again,
somewhere else, within an agreed time and with an agreed data loss. In this incident the database copy
was the easy part. The service also needed Terraform state, a container image, credentials, a DNS change
and a tested procedure, and **each of those lived only in the failed region**.
**We had backups but not disaster recovery: our backups shared a failure domain with production, and our
recovery process had never been tested.**

### 2. Why is "fully Terraformed, just re-apply" a dangerous sentence?

Because Terraform code depends on things outside the code. In this incident:

| Hidden dependency | What actually happened |
|---|---|
| State backend in the primary region | `terraform plan` failed with 403 for both DR and DNS |
| Container image in a regional registry | No image in Singapore; rebuilt from source |
| Module behaviour | The RDS module would have created an empty database |
| Credentials | Only in the Mumbai Secrets Manager (solved because RDS creates a new managed secret on restore) |
| Data | Terraform creates infrastructure, not data; data came from a snapshot copy |
| ClickOps drift | Hand-made RDS instances blocked a Terraform destroy during preparation |
| Never tested | Every one of the above was found at incident time |

**Infrastructure as code is necessary for DR but not sufficient. The runbook claimed the code was
region-independent, but it had never been applied to a second region, and it depended on state, images,
secrets and data that existed only in the failed region.**

### 3. What data did you lose, and how would the business find the affected customers?

Lost: every order committed after the newest data that reached Singapore and before the failure,
**221 orders, ids 59-279, from 08:09:50 to 08:46:30 UTC**. Measured on the restored database:
`max(id) = 58`, `max(created_at) = 08:09:40.508`; RPO = T_last_write (08:46:30.343) − 08:09:40.508 =
**36 min 49.835 s**. Every logged id above 58 in `writes.csv` is a lost order.

How a real business finds the affected customers (sources **outside** the failed database):
- **Payment gateway records.** A captured payment without a matching order is the worst case: the customer paid and we have no record.
- Order confirmation emails/SMS from third-party providers.
- Logs shipped out of the region (ALB access logs in a replicated bucket, analytics events).
- Customer support tickets ("I paid but have no order").
- **The Mumbai database itself** once the region recovers: it was stopped, not destroyed, and holds all 221.

Reconciliation plan: when Mumbai is reachable, export ids 59-279 and re-insert them into Singapore
**with their original ids**. This works because the Singapore sequence was moved to 1,000,000 before
traffic arrived, so there are no collisions.

**Projected RPO was 1 hour per policy; measured RPO was 36 min 50 s. 221 orders were lost and are
recoverable from the Mumbai database.**

### 4. What happens to Mumbai's resources when the region recovers? What is the split-brain risk?

Nothing in Mumbai was deleted. When the region recovers:
- The load balancer is still live and DNS caches may still send some clients there.
- **AWS automatically restarts the stopped RDS instance after 7 days (around 2026-12-23)**.
- The ECS service is at 0, but anyone running `restore-region.sh` or a Terraform apply could bring it back.
- `envs/dns` state still points at Mumbai, so a routine apply would move traffic back.

Split brain means two databases accepting writes, each believing it is the primary. Here that would mean
duplicate order IDs (both regions issued ids in the 59-279 range until we moved the Singapore sequence),
double processing, and an expensive manual merge.

Prevention: **fence the old primary** the moment Mumbai is reachable, before anything else:
keep ECS at 0 and remove its autoscaling, block the RDS security group or rotate its credentials,
fix `envs/dns` in code so it points at Singapore, and record the fencing in the incident channel.
Failback is a planned operation (Scenario 1.4), never automatic.

**After failover, there must be exactly one writable primary. The old primary must be fenced before the
region recovers, not after.**

### TTL: what it did and why it should have been lowered before

The TTL (300 s) tells resolvers how long they may reuse an answer. After the record changed at 10:31:04,
the authoritative servers answered with Singapore within seconds, but each client kept its cached Mumbai
answer until its own TTL expired: the monitor switched at 10:31:20, the writer at 10:31:50. With an
unlucky cache timing, the switch could have taken up to 5 minutes longer. Lowering the TTL (e.g. to 60 s)
**before** an incident shortens that window; lowering it *during* the incident does not help, because
clients have already cached the old answer with the old TTL.

## Action items

| # | Action | Type | Owner | Due | Ticket |
|---|---|---|---|---|---|
| 1 | Fence Mumbai: ECS 0 + autoscaling 0/0, RDS stopped. **Verified 2026-12-16 11:08.** Open: RDS auto-starts ~2026-12-23 08:46 UTC; must be handled (stop again or fail back) before then | mitigate | Likith Kumar | 2026-12-23 | SIM-1.1-A1 |
| 2 | Bring the DNS record back under code. **Done 2026-12-16 11:08** (`envs/dns` → Singapore, no drift). Remaining: manage the manual state bucket from code | mitigate | Likith Kumar | Scenario 1.3 | SIM-1.1-A2 |
| 3 | Reconcile the 221 lost orders from the Mumbai DB into Singapore with their original ids. **Deferred to the planned failback (Scenario 1.4)** to avoid running two live databases | mitigate | Likith Kumar | Scenario 1.4 | SIM-1.1-A3 |
| 4 | Separate Terraform backend per region; DR state must not depend on the primary | prevent | Likith Kumar | Scenario 1.3 | SIM-1.1-A4 |
| 5 | ECR cross-region replication | prevent | Likith Kumar | Scenario 1.3 | SIM-1.1-A5 |
| 6 | RDS cross-region automated backup replication or read replica (target RPO 5 min) | prevent | Likith Kumar | Scenario 1.3 | SIM-1.1-A6 |
| 7 | Secrets Manager replica secret (or document the RDS-managed-secret behaviour) | prevent | Likith Kumar | Scenario 1.3 | SIM-1.1-A7 |
| 8 | Route 53 failover routing with health checks; TTL 60 s | prevent | Likith Kumar | Scenario 1.3 | SIM-1.1-A8 |
| 9 | Scripted recovery (stretch goal) and pre-written triage commands to cut triage time | mitigate | Likith Kumar | Scenario 1.3 | SIM-1.1-A9 |
| 10 | Status updates on a timer; timestamp every command (`date -u`) | detect | Likith Kumar | next game day | SIM-1.1-A10 |
| 11 | Pin transitive Python dependencies (lock file) so rebuilt images are reproducible | prevent | Likith Kumar | Scenario 1.3 | SIM-1.1-A11 |
| 12 | Availability alarms: `HealthyHostCount < 1` + synthetic check, missing data = breaching (5xx alarm cleared itself at 08:55) | detect | Likith Kumar | next change | SIM-1.1-A12 |

Full list with detail: [`preventive-changes.md`](preventive-changes.md).

## Lessons learned

1. Backups that live in the failed region are not disaster recovery.
2. Terraform state is a dependency like any other; put it where the disaster isn't.
3. "Fully Terraformed" means nothing until it has been applied in the other region.
4. Validate the target before moving traffic; the ID collision would otherwise have hit real customers.
5. Most of the RTO was people working out what to do, not machines doing it. Write it down in advance.

_Hint levels used (assignment pack 0.4): level 3 for the failover decision write-up and for the Terraform
state recovery options; the choice of option was made by the incident commander._
