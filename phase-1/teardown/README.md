# Teardown (2026-12-16)

The lab was removed after Scenarios 1.1 and 1.3 were written up. Every step with a UTC time is in
[`teardown.log`](teardown.log).

## Order and why

1. **Back up every Terraform state** before touching anything (kept off-repo).
2. **DNS first** (zone, failover records, health check). Nothing needs DNS failover once both regions are going.
3. **Empty what blocks a destroy**: versioned S3 buckets (every version and delete marker), ECR images.
4. **Take one final snapshot** of the Singapore DB (the promoted primary, which has all orders), then delete
   the other 9 manual snapshots.
5. **Turn off deletion protection** on the Mumbai DB through Terraform. The plan had to show only that change.
6. **Destroy `dr` and `production`** in parallel (different regions, different state).
7. **Destroy part of `shared`**: the incident-responder role and the Singapore state bucket.
8. **Sweep** every region for leftovers.

## What went wrong

- The DR destroy failed on the app security group (`DependencyViolation`). A **manually created** security
  group from an earlier restore (`octabyte-dr-restore-db-sg`) still referenced it. Terraform didn't know
  about it, so it couldn't remove it. I deleted it by hand and the retry succeeded. Lesson: anything created
  by hand during an incident must be imported or deleted afterwards, or it will block cleanup.
- The first `shared` destroy plan also removed the GitHub deploy roles' policies, because they reference the
  ECR repository. **Not applied**. I re-planned keeping the (empty, free) repository, so CI roles stay intact.
  Read every line of a destroy plan, especially when using `-target`.

## Kept on purpose

| What | Why | Cost |
|---|---|---|
| Snapshot `octabyte-final-all-orders-20261216` (Singapore, 20 GB, encrypted) | All orders, in case the data is ever needed | ≈ $2/month |
| GitHub OIDC provider + deploy roles, ECR repo (empty) | CI/CD identity, reusable | $0 |
| Budget alerts ($10, $25) | Cost guardrail | $0 |
| S3 bucket `octabyte-tfstate` (Mumbai) | Holds `shared` and older states | cents |

The DB master secret is scheduled for deletion and is deleted automatically after its 7-day recovery window.

## The code after teardown

`Terraform/` still describes the last deployed design (warm standby, Singapore promoted to primary).
To redeploy, the Singapore state bucket must be recreated first (`envs/shared`), because `dr` and `dns` keep
their state there.
