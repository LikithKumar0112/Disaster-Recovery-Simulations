# Step 5: automatic DNS failover

Done 2026-12-16. Log: [`evidence/step5.log`](../evidence/step5.log). Code: `Terraform/envs/dns/main.tf`
(state in the Singapore bucket).

## How it works

```
Route 53 health checkers (16 reported) ── every 30 s ──► GET http://<mumbai-alb>/ready  (checks the DB)

api.octabyte-drlab.test   CNAME, TTL 60
  PRIMARY   (set "primary-mumbai",      health check) → octabyte-production-alb-…ap-south-1
  SECONDARY (set "secondary-singapore")                 → octabyte-dr-alb-…ap-southeast-1
```

- 3 consecutive failures per checker (≈ 90 s) → Mumbai unhealthy → name servers answer Singapore.
- Clients switch when their cached answer expires (TTL 60 s, was 300 s).
- **Expected DNS failover time: ≈ 2-3 min, with no human action and no AWS API call.** To be measured in step 6.
- Reads work in Singapore immediately; writes need the human-approved promotion (ADR-001).

## Applied

| Check | Result |
|---|---|
| Plan | 2 add, 1 change (the old record became PRIMARY in one atomic Route 53 change: no resolution gap), 0 destroy |
| Health checkers | 16 / 16 report success |
| All 4 name servers | Mumbai ALB, TTL 60 |
| Via the DNS name | `/ready` 200 |
| Drift | None |

## Design notes

- **CNAME failover records, not alias A records:** same behaviour, and the measurement tools (which resolve
  the CNAME and honour its TTL) stay identical between SIM-1.1 and the re-test, so the RTO comparison is fair.
- **No health check on SECONDARY:** if both regions were unhealthy, Route 53 would still answer with
  something rather than nothing.
- **It fails back automatically too.** After the DR database is promoted, Mumbai must be fenced so its
  health check stays failed, and this config changed so Singapore is primary. Otherwise a recovered
  Mumbai takes traffic back to the old database (split brain). This goes into the runbook.
- **Static stability:** the failover decision is made by Route 53's data plane (health checkers and name
  servers), which is designed to keep working during regional events. Nothing has to be created, changed or
  applied during the incident.
- Cost: $0.50/month (one health check on an AWS endpoint).
