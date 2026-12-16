# Status updates: SIM-1.1 (simulated) Date: 16-12-2026

Cadence: every 30 minutes (CTO instruction). Times in UTC.

---

## Update #1: 09:12 UTC (SEV-1)

**Status:** Investigating, preparing failover to Singapore (ap-southeast-1).

**Impact:** The storefront API is fully down for all customers since 08:46:50 UTC. Browsing and
checkout both fail (HTTP 503). No orders can be placed.

**What we know:**
- Customers are still routed to Mumbai (DNS unchanged); the Mumbai load balancer answers with 503,
  meaning no healthy application servers behind it.
- AWS APIs in ap-south-1 are unreachable for the response team; AWS Health reports elevated errors
  in ap-south-1. We are treating this as a regional impairment, not an application bug.
- Singapore AWS APIs are healthy. A copy of the production database from 08:09:47 UTC exists there.

**What we don't know yet:**
- When Mumbai will recover (AWS gives no ETA).
- Exactly what is missing in Singapore to run the service (inventory in progress).
- How much order data written after 08:09:47 UTC will be lost if we fail over.

**Next step:** Complete the dependency inventory, then decide on failover.

**Next update:** 09:40 UTC

---

## Update #2: <HH:MM> UTC (SEV-1), late: was due 09:42

**Status:** Investigating. Failover decision in progress.

**Impact:** Unchanged. Full storefront outage since 08:46:50 UTC (reads and writes fail).

**What changed since update #1:**
- Customer impact confirmed from outside AWS (DNS answers, API returns 503 for reads and writes).
- Dependency inventory complete. Singapore has a copy of the database (as of 08:09:47 UTC) and working DNS,
  but our infrastructure tooling, application image and database credentials are only in Mumbai.
  Recovery in Singapore is possible but needs these gaps solved first.
- Orders written between 08:09:47 and 08:46:30 UTC (about 221) are not in the Singapore copy.

**Next step:** Failover decision, then restore Terraform capability for Singapore.

**Next update:** <HH:MM + 30> UTC
