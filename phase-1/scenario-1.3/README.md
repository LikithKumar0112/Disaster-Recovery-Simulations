# Scenario 1.3: Warm standby with automated failover

**Rebuilt the DR design after SIM-1.1 and re-ran the same Mumbai outage: reads came back automatically in
2 min 30 s (was 1 h 44 min), writes in 21 min 30 s after a human-approved promotion, and no acknowledged
order was lost (was 221).**

> This is a self-built simulation lab, not a production incident.

![SIM-1.3 timeline built from the synthetic monitor and write generator CSVs](evidence/rto-timeline.png)

## Before / after (same tooling, same outage)

| | SIM-1.1 (backup & restore) | **SIM-1.3 (warm standby)** | Board target |
|---|---|---|---|
| Read RTO | 1 h 44 min 30 s | **2 min 30 s** (automatic) | |
| Write RTO | 1 h 45 min 20 s | **21 min 30 s** | 30 min ✅ |
| RPO | 36 min 49.8 s | **0 s** | 5 min ✅ |
| Orders lost | 221 | **0** | |
| Manual infrastructure steps during the incident | 3 (state bucket, DNS change, DB sequence) | **1** (promotion, by design) | |
| DR cost | ≈ $0 standing | ≈ $65/month (₹5,750) | ≤ ₹8,000 ✅ |

Of the 21.5 minutes of write downtime, the machine part was small: DNS failover 2.5 min, promotion 17 s.
The rest was human: triage, a ~10-minute detour through the superseded runbook, and the decision.

## Architecture

```mermaid
flowchart LR
  C[Clients<br/>us-east-1] -->|api.octabyte-drlab.test<br/>CNAME, TTL 60| R53{Route 53<br/>failover routing}
  HC[Health checkers<br/>GET /ready every 30 s] -.-> ALB1
  R53 -->|PRIMARY while healthy| ALB1
  R53 -->|SECONDARY| ALB2
  subgraph MUM[ap-south-1 Mumbai: primary]
    ALB1[ALB] --> ECS1[ECS x2] --> DB1[(RDS primary)]
    ECR1[ECR] 
    SEC1[Secret]
    S31[S3 uploads]
    TF1[(TF state: production, shared)]
  end
  subgraph SIN[ap-southeast-1 Singapore: warm standby]
    ALB2[ALB] --> ECS2[ECS x1] --> DB2[(RDS read replica)]
    ECR2[ECR replica]
    SEC2[Secret replica]
    S32[S3 uploads replica]
    TF2[(TF state: dr, dns)]
  end
  DB1 == async WAL streaming, ~1 s ==> DB2
  ECR1 -. replication .-> ECR2
  SEC1 -. replication .-> SEC2
  S31 -. replication .-> S32
```

**During a Mumbai outage:** health checks fail (≈ 90 s) → Route 53 answers Singapore → clients follow within
the 60 s TTL → **reads work** from the replica. A human confirms the outage and **promotes** the replica
(≈ 17 s to first write here) → **writes work**. Then Mumbai is fenced and the code is changed so Singapore is
the primary.

## What was built (each item fixes a SIM-1.1 finding)

| Step | Change | Detail |
|---|---|---|
| 1 | Planned failback to Mumbai; 221 lost orders recovered | [`failback.md`](notes/failback.md) |
| 2 | Terraform state per region (`use_lockfile`), Singapore bucket in code | [ADR](adr-001-dr-strategy.md#implementation-note-terraform-state-and-locking-done-2026-12-16) |
| 3 | ECR replication; DB password in our own secret, replicated, write-only (never in state) | [`step3-image-and-secret.md`](notes/step3-image-and-secret.md) |
| 4 | Cross-region read replica, DR app on the replicated image and secret, S3 uploads replication | [`step4-warm-standby.md`](notes/step4-warm-standby.md) |
| 5 | Route 53 failover records + health check on `/ready`, TTL 300 → 60 s | [`step5-dns-failover.md`](notes/step5-dns-failover.md) |
| 6 | Re-test with runbook v2, measured | [`incident-log.md`](incident-log.md), [`runbook-v2.md`](runbook-v2.md) |

Strategy choice and costs: [`adr-001-dr-strategy.md`](adr-001-dr-strategy.md), [`cost-estimate.md`](notes/cost-estimate.md).

## Findings worth knowing

1. **RDS can't create a read replica when RDS manages the master password.** The password had to move to a
   self-managed, replicated secret first.
2. **A password change is a deployment.** The ECS module ignores task-definition changes (CI owns deploys),
   so the service kept the old password: 3 min 45 s of 503s.
3. **ECR replication only copies new pushes**, and re-pushing the same tag is a no-op. A new tag was needed.
4. **Turning an existing DB into a replica is a replacement**, though Terraform planned it as an in-place
   update. Done with an explicit `-replace` after a safety snapshot.
5. **`ReplicaLag` showed 55 s while real lag was ~1 s**: on PostgreSQL it grows while the primary is idle.
6. **An RDS instance with replicas can't be stopped**, so the re-test kept the Mumbai DB running with no app.
7. **Two runbooks = one wrong runbook.** The responder followed the old one for ~10 minutes. v1 now carries a
   SUPERSEDED banner.
8. **`terraform apply -target` also applies dependencies**: a planned two-phase DNS change ran as one apply.
   No client was affected; split changes with variables, not `-target`.

## Answers to the assignment questions

**Why do many companies keep database failover manual even when DNS failover is automatic?**
Because the two mistakes cost very differently. A wrong DNS failover is reversible: when the primary is
healthy again, traffic goes back. A wrong promotion is not: a promoted replica can't follow the primary again,
and if the primary was only unreachable *from the health checkers* (a network partition), both databases now
accept writes (split brain), which means duplicate ids, double charges and a manual merge. Health checks see
"I can't reach it", not "it is down". A human can confirm with more signals (AWS status, other regions,
the API), fence the old primary, and accept the data-loss window on behalf of the business. The cost is
minutes of RTO; here, the promotion itself took 17 seconds once decided.

**What is static stability, and how does it apply to control-plane APIs during a regional event?**
A statically stable system keeps working during a failure without having to *change* anything. During a
regional event, control-plane APIs (create, modify, scale, Terraform) are the first things to be slow,
throttled or unavailable, while data planes (serving traffic, DNS answers, replication) are built to keep
running. SIM-1.1 depended on the control plane for everything: creating buckets, restoring a DB, building
an image, changing DNS. In SIM-1.3 the standby already exists and Route 53 failover is decided by its data
plane (health checkers and name servers), so reads recover with **no API call at all**. Remaining
dependency: the promotion (`PromoteReadReplica`) is a control-plane call in the DR region. Fully static
stability would need a database that is already writable in both regions (e.g. Aurora Global Database
write forwarding or an active-active design), at much higher cost.

**What does this DR architecture not protect against?**
- **Logical corruption and bad deletes.** A `DELETE` or a bad migration replicates to Singapore in about a
  second, and S3 replication copies delete markers. The defence is point-in-time recovery and S3 versioning
  (Scenario 1.2).
- **Account-level failures**: compromised credentials, account suspension, a bad IAM change. Both regions are
  in one AWS account.
- **Bad deploys**: the same image is replicated everywhere.
- **Data in flight**: replication is asynchronous; a real regional failure can lose the last seconds of
  writes (0 here, because writes stopped at the app before the DB was cut off).
- **Clients that ignore DNS TTLs** (some JVMs, corporate resolvers) keep using the dead region longer.
- **Mumbai coming back by itself**: AWS restarts a stopped RDS instance after 7 days, and Route 53 fails
  back automatically if Mumbai looks healthy. Fencing and making Singapore primary in code are part of the
  runbook for that reason.

## Files

**Read these** (the deliverables):

| File | What it is |
|---|---|
| [`adr-001-dr-strategy.md`](adr-001-dr-strategy.md) | Architecture decision: why warm standby, options compared with cost and RTO/RPO |
| [`runbook-v2.md`](runbook-v2.md) | The failover runbook used in the re-test |
| [`incident-log.md`](incident-log.md) | Re-test timeline, minute by minute |

**Supporting material:**

| Folder | What's in it |
|---|---|
| [`notes/`](notes/) | How each piece was built, in order: [failback](notes/failback.md), [image + secret](notes/step3-image-and-secret.md), [warm standby](notes/step4-warm-standby.md), [DNS failover](notes/step5-dns-failover.md), [cost estimate](notes/cost-estimate.md) |
| [`evidence/`](evidence/) | Raw data: `synthetic.csv`, `writes.csv`, `replica-before-promotion.txt`, one log per step, the chart, and `screenshots/` (Route 53 health check, failover records, RDS promotion events, ALB metrics in both regions) |

## What I'd do differently in real production

- Rehearse the promotion with the real runbook every quarter; the slowest part was the human, not AWS.
- Put a heartbeat writer on the primary so replica-lag alerts mean something.
- Use credential rotation with overlapping users so a password change never breaks running tasks.
- Consider Aurora Global Database if the business needs write RTO in minutes without a human.

## After the project

The whole lab was torn down once the write-up was done; one final database snapshot was kept. See
[`../teardown/`](../teardown/).
