"""TTL-honouring resolver for the lab's non-delegated Route 53 zone.

The lab zone (e.g. octabyte-drlab.test) is not delegated from a registrar, so
public resolvers return NXDOMAIN. This module queries the zone's authoritative
name servers directly with `dig` and caches each answer for its TTL, exactly as
a recursive resolver would. That is what makes the record TTL show up in the
measured RTO after a DNS failover.

Standard library only (plus the `dig` binary).
"""

import subprocess
import time
from typing import Optional, Tuple


class TTLResolver:
    def __init__(self, nameserver: str, honour_ttl: bool = True):
        self.nameserver = nameserver
        self.honour_ttl = honour_ttl
        self._cache = {}  # hostname -> (target, ttl, fetched_at)

    def _query(self, hostname: str) -> Tuple[str, int]:
        out = subprocess.run(
            ["dig", "+noall", "+answer", "+time=3", "+tries=2",
             f"@{self.nameserver}", hostname, "CNAME"],
            capture_output=True, text=True, timeout=15, check=False,
        ).stdout
        for line in out.splitlines():
            parts = line.split()
            # name TTL IN CNAME target
            if len(parts) >= 5 and parts[3] == "CNAME":
                return parts[4].rstrip("."), int(parts[1])
        raise LookupError(f"no CNAME for {hostname} at {self.nameserver}")

    def resolve(self, hostname: str) -> Tuple[str, float, bool]:
        """Return (target, answer_age_seconds, from_cache)."""
        now = time.monotonic()
        cached: Optional[tuple] = self._cache.get(hostname)
        if self.honour_ttl and cached and now - cached[2] < cached[1]:
            return cached[0], now - cached[2], True
        target, ttl = self._query(hostname)
        self._cache[hostname] = (target, ttl, now)
        return target, 0.0, False
