# Evidence: Scenario 1.1 pre-injection baseline (2026-12-16)

**Status:** Setup complete. Fault not yet injected.

## Key timestamps (UTC)

| Marker | Value | Source |
|---|---|---|
| Synthetic monitor started | 2026-12-16 08:08:50 | `synthetic.csv` row 1 |
| Seed complete (50 records, ids 8-57) | last `created_at` 2026-12-16 08:09:28.248 | `seed.csv` |
| Write generator started (run `85b1ae`, every 10 s) | first `created_at` 2026-12-16 08:09:40.508 (id 58) | `writes.csv` |
| **T_snapshot** | **2026-12-16 08:09:47.810** | `octabyte-prod-pre-incident-20261216-0809` (Mumbai), `OriginalSnapshotCreateTime` |
| Snapshot copied to Singapore | available 08:16:04 (copy `SnapshotCreateTime` 08:15:35) | `copy-db-snapshot`, re-encrypted with Singapore `aws/rds` key |
| T_last_write | _recorded at injection: last `ok=True` row in `writes.csv`_ | |

> When computing RPO, use the copy's `OriginalSnapshotCreateTime` (08:09:47.810), not its
> `SnapshotCreateTime` in Singapore (08:15:35), which is the time of the copy.

## What exists in Singapore at this point

| Dependency | Copy in Singapore? |
|---|---|
| DB snapshot of production data | Yes: `octabyte-prod-pre-incident-20261216-0809` |
| Other snapshots | `octabyte-dr-baseline-20261215`, `octabyte-dr-db-final-20261216` (DR test data, not production) |
| Container image | No (ECR repo empty) |
| DB secret | No |
| Network | VPC 10.30.0.0/16 + security groups only |
| Terraform state | No (all state in `s3://octabyte-tfstate`, ap-south-1) |
| DNS | Route 53 is global; record points to the Mumbai ALB, TTL 300 |

## Measurement tools running (workstation, us-east-1)

- `synthetic_monitor.py` → `synthetic.csv` (GET `/ready` every 30 s via `api.octabyte-drlab.test`, TTL-honouring)
- `write_generator.py` → `writes.csv` (POST `/api/items` every 10 s via the same name)

Both run detached (`setsid nohup`) and keep running through the incident and recovery.
