#!/usr/bin/env python3
"""Synthetic availability monitor (assignment pack 2.0).

Hits a health endpoint every N seconds (default 30) and appends one CSV row
per check. The CSV is the raw evidence for the measured RTO:

    RTO = first successful check after the outage - first failed check

CSV columns:
    timestamp_utc, status, latency_ms, ok, target, dns_from_cache, dns_age_s, error

`status` is the HTTP status code, or 0 when no HTTP response was received
(timeout, connection refused, DNS failure).

Examples:
    # Through the lab DNS name (follows a Route 53 change, honouring TTL)
    python3 synthetic_monitor.py --host api.octabyte-drlab.test \
        --nameserver ns-62.awsdns-07.com --out ../scenario-1.1/evidence/synthetic.csv

    # Direct to a load balancer (no DNS involved)
    python3 synthetic_monitor.py --url http://<alb-dns> --out synthetic-direct.csv

Note: this app's /health is liveness-only; /ready checks the database, which is
what the assignment's "/health" requires. Default path is therefore /ready.
"""

import argparse
import csv
import os
import sys
import time
import urllib.error
import urllib.request
from datetime import datetime, timezone

from labdns import TTLResolver

FIELDS = ["timestamp_utc", "status", "latency_ms", "ok", "target",
          "dns_from_cache", "dns_age_s", "error"]


def check(base_url: str, path: str, host_header, timeout: float):
    req = urllib.request.Request(base_url + path, method="GET")
    if host_header:
        req.add_header("Host", host_header)
    start = time.monotonic()
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            resp.read()
            return resp.status, (time.monotonic() - start) * 1000, ""
    except urllib.error.HTTPError as e:
        return e.code, (time.monotonic() - start) * 1000, f"HTTP {e.code}"
    except Exception as e:  # noqa: BLE001 - every failure is a data point
        return 0, (time.monotonic() - start) * 1000, f"{type(e).__name__}: {e}"


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    target = ap.add_mutually_exclusive_group(required=True)
    target.add_argument("--host", help="DNS name in the lab zone, e.g. api.octabyte-drlab.test")
    target.add_argument("--url", help="Base URL to hit directly, e.g. http://my-alb")
    ap.add_argument("--nameserver", help="Authoritative NS for --host")
    ap.add_argument("--no-ttl-cache", action="store_true",
                    help="Re-resolve on every check (measures authoritative change, not resolver behaviour)")
    ap.add_argument("--path", default="/ready")
    ap.add_argument("--interval", type=float, default=30.0)
    ap.add_argument("--timeout", type=float, default=10.0)
    ap.add_argument("--count", type=int, default=0, help="Stop after N checks (0 = run forever)")
    ap.add_argument("--out", required=True, help="CSV file to append to")
    args = ap.parse_args()
    if args.host and not args.nameserver:
        ap.error("--host requires --nameserver")

    resolver = TTLResolver(args.nameserver, honour_ttl=not args.no_ttl_cache) if args.host else None
    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    new_file = not os.path.exists(args.out) or os.path.getsize(args.out) == 0

    with open(args.out, "a", newline="") as f:
        w = csv.DictWriter(f, fieldnames=FIELDS)
        if new_file:
            w.writeheader()
        start = time.monotonic()
        n = 0
        while args.count == 0 or n < args.count:
            ts = datetime.now(timezone.utc).isoformat(timespec="milliseconds")
            row = {"timestamp_utc": ts, "dns_from_cache": "", "dns_age_s": ""}
            try:
                if resolver:
                    tgt, age, cached = resolver.resolve(args.host)
                    row.update(target=tgt, dns_from_cache=cached, dns_age_s=f"{age:.0f}")
                    status, ms, err = check(f"http://{tgt}", args.path, args.host, args.timeout)
                else:
                    row["target"] = args.url
                    status, ms, err = check(args.url.rstrip("/"), args.path, None, args.timeout)
            except Exception as e:  # noqa: BLE001 - DNS failure is also an outage signal
                status, ms, err = 0, 0.0, f"DNS {type(e).__name__}: {e}"
                row.setdefault("target", "")
            row.update(status=status, latency_ms=f"{ms:.0f}", ok=200 <= status < 300, error=err)
            w.writerow(row)
            f.flush()
            print(",".join(str(row.get(k, "")) for k in FIELDS), flush=True)
            n += 1
            # Fixed-rate schedule: no drift from slow checks.
            time.sleep(max(0.0, start + n * args.interval - time.monotonic()))


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        sys.exit(0)
