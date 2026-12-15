#!/usr/bin/env python3
"""Write-load generator (assignment pack 2.0).

Creates one record every N seconds (default 10) via POST /api/items and logs
every attempt locally. The CSV is the raw evidence for the measured RPO:

    T_last_write = created_at of the last row with ok=True
    RPO          = T_last_write - max(created_at) in the restored database
    Lost records = every logged id greater than max(id) in the restored database

This app's /api/items stands in for the assignment's /orders API; each item
row carries id and created_at, which is all RPO measurement needs.

CSV columns:
    client_ts_utc, seq, name, status, ok, id, created_at, latency_ms, target, error

Examples:
    # Seed ~50 records quickly before taking T_snapshot
    python3 write_generator.py --url http://<alb> --prefix SEED --count 50 --interval 0.5 \
        --out ../scenario-1.1/evidence/seed.csv

    # Continuous load through the lab DNS name
    python3 write_generator.py --host api.octabyte-drlab.test --nameserver ns-62.awsdns-07.com \
        --out ../scenario-1.1/evidence/writes.csv
"""

import argparse
import csv
import json
import os
import sys
import time
import urllib.error
import urllib.request
import uuid
from datetime import datetime, timezone

from labdns import TTLResolver

FIELDS = ["client_ts_utc", "seq", "name", "status", "ok", "id", "created_at",
          "latency_ms", "target", "error"]


def post_item(base_url: str, host_header, name: str, timeout: float):
    body = json.dumps({"name": name}).encode()
    req = urllib.request.Request(base_url + "/api/items", data=body, method="POST",
                                 headers={"Content-Type": "application/json"})
    if host_header:
        req.add_header("Host", host_header)
    start = time.monotonic()
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            data = json.loads(resp.read() or b"{}")
            return resp.status, data, (time.monotonic() - start) * 1000, ""
    except urllib.error.HTTPError as e:
        return e.code, {}, (time.monotonic() - start) * 1000, f"HTTP {e.code}"
    except Exception as e:  # noqa: BLE001 - every failure is a data point
        return 0, {}, (time.monotonic() - start) * 1000, f"{type(e).__name__}: {e}"


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    target = ap.add_mutually_exclusive_group(required=True)
    target.add_argument("--host", help="DNS name in the lab zone")
    target.add_argument("--url", help="Base URL to hit directly")
    ap.add_argument("--nameserver", help="Authoritative NS for --host")
    ap.add_argument("--prefix", default="ORDER", help="Record name prefix (ORDER, SEED, ...)")
    ap.add_argument("--interval", type=float, default=10.0)
    ap.add_argument("--timeout", type=float, default=10.0)
    ap.add_argument("--count", type=int, default=0, help="Stop after N attempts (0 = forever)")
    ap.add_argument("--out", required=True, help="CSV file to append to")
    args = ap.parse_args()
    if args.host and not args.nameserver:
        ap.error("--host requires --nameserver")

    resolver = TTLResolver(args.nameserver) if args.host else None
    run_id = uuid.uuid4().hex[:6]
    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    new_file = not os.path.exists(args.out) or os.path.getsize(args.out) == 0
    print(f"run_id={run_id} logging to {args.out}", file=sys.stderr, flush=True)

    with open(args.out, "a", newline="") as f:
        w = csv.DictWriter(f, fieldnames=FIELDS)
        if new_file:
            w.writeheader()
        start = time.monotonic()
        seq = 0
        while args.count == 0 or seq < args.count:
            seq += 1
            name = f"{args.prefix}-{seq:06d}-{run_id}"
            row = {"client_ts_utc": datetime.now(timezone.utc).isoformat(timespec="milliseconds"),
                   "seq": seq, "name": name}
            try:
                if resolver:
                    tgt, _, _ = resolver.resolve(args.host)
                    row["target"] = tgt
                    status, data, ms, err = post_item(f"http://{tgt}", args.host, name, args.timeout)
                else:
                    row["target"] = args.url
                    status, data, ms, err = post_item(args.url.rstrip("/"), None, name, args.timeout)
            except Exception as e:  # noqa: BLE001
                status, data, ms, err = 0, {}, 0.0, f"DNS {type(e).__name__}: {e}"
                row.setdefault("target", "")
            row.update(status=status, ok=status == 201, id=data.get("id", ""),
                       created_at=data.get("created_at", ""), latency_ms=f"{ms:.0f}", error=err)
            w.writerow(row)
            f.flush()
            print(",".join(str(row.get(k, "")) for k in FIELDS), flush=True)
            time.sleep(max(0.0, start + seq * args.interval - time.monotonic()))


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        sys.exit(0)
