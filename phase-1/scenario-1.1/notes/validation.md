# Validation: Singapore before and after the DNS switch (SIM-1.1)

Criteria defined **before** checking (spec: "Define health criteria before you check them").

| # | Criterion | Pass condition | How measured |
|---|---|---|---|
| H1 | Health endpoint | `GET /ready` (checks DB) returns 200 | curl against the DR ALB, then via DNS |
| H2 | Read path | `GET /api/items` returns 200 with the restored production rows (seed ids 8-57 present) | curl + count |
| H3 | Write path | `POST /api/items` returns 201 with a new id | curl |
| H4 | Latency | p95 of 20 consecutive `/ready` checks < 1000 ms from us-east-1 | curl timing |
| H5 | Error rate | 0 failures in 20 consecutive `/ready` checks | curl status codes |
| H6 | Targets | All ECS tasks healthy in the ALB target group | `aws elbv2 describe-target-health` |

## Results

_(filled in below as each check runs)_
### Pre-DNS-switch, against the DR ALB directly (10:13:27-10:13:50 UTC, as responder)

| # | Result | Pass? |
|---|---|---|
| H1 | `/ready` → 200 `{"status":"ready"}` in 0.50 s | ✅ |
| H2 | `/api/items` → 200; 58 rows, `max(id)=58`, `max(created_at)=08:09:40.508`; seed ids 8-57 all present | ✅ |
| H3 | `POST /api/items` → 201, new `id=74` | ✅ (see finding) |
| H4 | 20 checks: p50 475 ms, p95 519 ms, max 528 ms | ✅ |
| H5 | 20/20 returned 200 | ✅ |
| H6 | 1/1 target healthy (10.30.23.201) | ✅ |

Raw output: `evidence/dr-validation.txt`, `evidence/dr-restored-items.json`.

**Finding: sequence jump.** The first write after the restore got `id=74`, not 59. PostgreSQL pre-logs
sequence values in batches (32 at a time), so a database restored from a snapshot resumes its sequence
ahead of the last committed row. Consequence: ids 59-279 were used in Mumbai for orders that are missing
here, and Singapore is now issuing ids in that same range. `id=74` already exists in both databases
for different orders (Mumbai: `ORDER-000017-85b1ae`; Singapore: `DR-VALIDATION-WRITE`). This is the
spec's split-brain "duplicate IDs" problem, observed for real.

### Post-DNS-switch, through `api.octabyte-drlab.test` (external clients, us-east-1)

| # | Result | Pass? |
|---|---|---|
| H1 | Synthetic monitor: first `/ready` 200 via the DR ALB at 10:31:20.147; all checks since are 200 | ✅ |
| H3 | Write generator: first 201 at 10:31:50.441 (`id=1000000`), continuous since | ✅ |
| H5 | No failed synthetic checks after the switch | ✅ |
| Seq | New ids start at 1,000,000: no collision with Mumbai ids 59-279 | ✅ |

Sequence fix (10:30:37-10:30:44, ECS Exec as responder): deleted validation row `id=74`
(`DR-VALIDATION-WRITE`), `setval('public.items_id_seq', 999999, true)`. Before: 59 rows, max 74.
After: 58 rows, max 58, next id 1,000,000.
