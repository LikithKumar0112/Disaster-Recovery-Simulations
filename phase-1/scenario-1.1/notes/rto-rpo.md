# RTO / RPO calculation: SIM-1.1 (measured, not estimated)

Raw evidence: `evidence/synthetic.csv`, `evidence/writes.csv`, `evidence/dr-restored-items.json`.
Policy (ShopKart DR policy): **RTO 4 h / RPO 1 h**.

![RTO/RPO timeline](../evidence/rto-timeline.png)

## Inputs (UTC, 2026-12-16)

| Marker | Time | Source |
|---|---|---|
| T_snapshot | 08:09:47.810 | snapshot `octabyte-prod-pre-incident-20261216-0809` (`OriginalSnapshotCreateTime`) |
| T_inject | 08:46:30 | chaos/injection.log |
| T_last_write | 08:46:30.343 (id 279) | writes.csv, last `ok=True` before the outage |
| T_detect | 08:46:50.147 | synthetic.csv, first failed check |
| Restored `max(created_at)` | 08:09:40.508 (id 58) | dr-restored-items.json |
| DNS change submitted / INSYNC | 10:31:04.755 / 10:31:36.184 | Route 53 change `C0720460116716341JSZJ` |
| First good synthetic check | 10:31:20.147 (DR ALB) | synthetic.csv |
| First good write | 10:31:50.441 (id 1000000) | writes.csv |

## RPO

```
RPO = T_last_write − restored max(created_at)
    = 08:46:30.343 − 08:09:40.508
    = 36 min 49.835 s
```

- **221 orders lost** (ids 59-279): every logged id greater than the restored `max(id)=58`.
- Note: the restored data ends at 08:09:40.508, 7.3 s *before* `T_snapshot`; the next write
  (id 59, 08:09:50) was committed after the snapshot point.
- **Within policy (1 h).** Margin: 23 min 10 s.

## RTO

```
RTO (customer view, synthetic) = first good check − first failed check
                               = 10:31:20.147 − 08:46:50.147
                               = 1 h 44 min 30 s   (209 consecutive failed checks)

RTO (write path)               = first good write − last good write
                               = 10:31:50.441 − 08:46:30.343
                               = 1 h 45 min 20 s
```

- **Within policy (4 h).** Margin: ~2 h 15 min.
- The two clients switched 30 s apart because each caches DNS for the 300 s TTL independently.
  The monitor's cache expired 16 s after the change was submitted (lucky timing); a client that had
  just refreshed would have kept using Mumbai for up to 300 s more. **Worst case added by TTL: 5 min.**

## Where the time went

| Phase | From → to | Duration |
|---|---|---|
| Detection | 08:46:30 → 08:46:50 | 20 s |
| Triage and inventory (incl. confirmation, status update #1, dependency checks) | 08:46:50 → 09:44:24 | 57 min 34 s |
| Decision | 09:44:24 → 09:48 | ~4 min |
| Restore Terraform state | 09:50 → 09:52:15 | ~2 min |
| Rebuild image | 09:55:16 → 09:56:03 | 47 s |
| RDS module fix + plan | 09:56 → 09:59:37 | ~4 min |
| Apply (RDS restore 12 m 36 s) | 09:59:37 → 10:12:32 | 12 min 55 s |
| ECS steady + validation + sequence fix | 10:12:32 → 10:30:44 | 18 min 12 s |
| DNS switch to first good check | 10:31:04 → 10:31:20 | 16 s |

**Biggest lever:** triage took over half the RTO. The second biggest is the RDS restore (~13 min),
which a cross-region read replica or a pre-built warm standby removes (Scenario 1.3).

## Against policy

| Metric | Policy | Measured | Breach? |
|---|---|---|---|
| RTO | 4 h | 1 h 44 min 30 s | No |
| RPO | 1 h | 36 min 49.835 s | No |
| Board's new target (Scenario 1.3) | RTO 30 min / RPO 5 min | as above | **Yes, both** |
