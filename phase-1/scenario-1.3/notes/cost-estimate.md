# Monthly cost estimate: DR options (lab sizes)

Prices: AWS Price List API, on-demand, pulled 2026-12-16. 730 h/month. ₹88 = $1 (assumption).
Lab sizes: db.t3.micro PostgreSQL single-AZ, 20 GB gp3; Fargate task 0.25 vCPU / 0.5 GB.

## Unit prices used (ap-southeast-1, the DR region)

| Item | Price |
|---|---|
| RDS db.t3.micro PostgreSQL single-AZ | $0.028 / h |
| RDS gp3 storage | $0.138 / GB-month |
| RDS backup storage (beyond free) | $0.095 / GB-month |
| ALB | $0.0252 / h (+ LCU, negligible at lab traffic) |
| Fargate | $0.05056 / vCPU-h, $0.00553 / GB-h |
| Public IPv4 address | $0.005 / h |
| Route 53 health check (AWS endpoint) | $0.50 / month |
| Secrets Manager replica | $0.40 / month |

## DR-region cost per option

| Line item | Backup & restore | Pilot light | **Warm standby (chosen)** | Active-active |
|---|---|---|---|---|
| Database | Replicated backups ~ $2 | Read replica $20.44 + storage $2.76 | Read replica $20.44 + storage $2.76 | Second writer: needs Aurora Global / redesign, ≥ $150 |
| ALB (+2 public IPs) | 0 (created at failover) | 0 (created at failover) | $18.40 + $7.30 | $25.70 |
| App tier | 0 | 0 | 1 task $11.25 + IP $3.65 | Full prod size, ≥ $30 |
| Route 53 health checks | 0 | $1.00 | $1.00 | $1.00 |
| Secret replica, ECR/S3 replication | ~$0.50 | ~$0.50 | ~$0.50 | ~$0.50 |
| **Total / month** | **≈ $3 (₹260)** | **≈ $25 (₹2,200)** | **≈ $65 (₹5,750)** | **≥ $210 (₹18,500)** |

- **Warm standby fits the ₹8,000/month ceiling** with ~₹2,250 margin.
- Inter-region replication traffic is billed per GB; at lab volume (well under 1 GB/month) it is cents.
- Lab mode: the standby is torn down between exercises, so actual spend is a few dollars.
