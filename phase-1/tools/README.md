# Phase 1 measurement tools

Raw-evidence generators for measured (not estimated) RTO and RPO, per assignment pack section 2.0.
Standard library only; needs Python 3.10+ and `dig`.

| Tool | Spec requirement | Measures |
|---|---|---|
| `synthetic_monitor.py` | Health check every 30 s → CSV `timestamp,status,latency` | **RTO** |
| `write_generator.py` | One order every 10 s, log each id + timestamp | **RPO** and lost records |
| `labdns.py` | (helper) | Resolves the non-delegated lab zone via its authoritative NS, caching for the record TTL like a real resolver |
| `write_generator_dr_baseline.py` | (historical) | Original 5 s generator used for the Singapore snapshot-restore baseline on 2026-12-15 |

**Run location:** the workstation is in `us-east-1`, outside both lab regions (`ap-south-1`, `ap-southeast-1`), so its view is an external one.

## Lab DNS

- Zone `octabyte-drlab.test` (Terraform: `Terraform/envs/dns`). Uses the reserved `.test` TLD and is **not delegated**, so public resolvers return NXDOMAIN. That is expected (the spec says "no paid domain needed").
- Name servers: `terraform -chdir=Terraform/envs/dns output name_servers`
- Manual check: `dig @ns-62.awsdns-07.com api.octabyte-drlab.test CNAME`

## Implementation differences from the assignment pack

| Spec | This repo | Handling |
|---|---|---|
| `GET /health` checks the DB (200/503) | `/health` = liveness only; `/ready` checks the DB | Monitor defaults to `/ready` |
| `POST /orders`, `GET /orders/latest`, `/orders/count` | `POST/GET /api/items` | Items carry `id` + `created_at`, which is all RPO needs; use SQL `max(id), max(created_at), count(*)` |

## Usage

```bash
cd phase-1/tools
NS=ns-62.awsdns-07.com
EV=../scenario-1.1/evidence

# Seed ~50 records (before T_snapshot)
python3 write_generator.py --host api.octabyte-drlab.test --nameserver $NS \
  --prefix SEED --count 50 --interval 0.5 --out $EV/seed.csv

# Long-running (use tmux / nohup)
nohup python3 synthetic_monitor.py --host api.octabyte-drlab.test --nameserver $NS \
  --out $EV/synthetic.csv > $EV/synthetic.stdout 2>&1 &
nohup python3 write_generator.py --host api.octabyte-drlab.test --nameserver $NS \
  --out $EV/writes.csv > $EV/writes.stdout 2>&1 &
```

## Computing the numbers

- **RTO** = first `ok=True` row after the outage − first `ok=False` row (`synthetic.csv`). With TTL caching on, this includes DNS propagation; run a second monitor with `--no-ttl-cache` to separate "authoritative DNS changed" from "resolvers saw it".
- **T_last_write** = `created_at` of the last `ok=True` row in `writes.csv` (server time, not `client_ts_utc`).
- **RPO** = T_last_write − `max(created_at)` in the restored DB. Lost records = logged ids greater than the restored `max(id)`.
