# Evidence: incident-responder role (2026-12-16)

**Status:** Implemented and tested successfully. Pre-injection setup for Scenario 1.1 (assignment pack 9.1: "From then on, work only as the responder").

## What was built (`Terraform/envs/shared`)

| Resource | Purpose |
|---|---|
| `aws_iam_role.incident_responder` (`octabyte-assignment-incident-responder`) | Identity used for the whole incident. Trusts only `role/DevOps-workstation`. |
| `AdministratorAccess` attachment | The responder must rebuild VPC, IAM, ECS, RDS, ALB and DNS in the DR region via Terraform. |
| Inline `deny-self-and-admin-role-modification` | Explicit Deny on IAM changes to the responder role and the workstation role, so the injected region-deny policy cannot be removed by the responder. |

Apply: 3 added, 0 changed, 0 destroyed. `envs/shared` drift check afterwards: no changes.

## Workstation CLI profile (`~/.aws/config`, not in Git, no keys)

```ini
[profile responder]
role_arn = arn:aws:iam::897545289989:role/octabyte-assignment-incident-responder
credential_source = Ec2InstanceMetadata
role_session_name = incident-responder
region = ap-southeast-1
```

Use with `--profile responder` or `export AWS_PROFILE=responder`. Credentials refresh automatically (role chaining from an instance role caps sessions at 1 h).

## Tests

| # | Test (as responder) | Expected | Result |
|---|---|---|---|
| 1 | `sts get-caller-identity` | responder assumed-role ARN | `assumed-role/octabyte-assignment-incident-responder/incident-responder` |
| 2 | `iam tag-role` on own role | Denied | `AccessDenied ... with an explicit deny` |
| 3 | `iam delete-role-policy` on own guard | Denied | `AccessDenied ... with an explicit deny` |
| 4 | `iam put-role-policy` on `DevOps-workstation` | Denied | `AccessDenied ... with an explicit deny` |
| 5 | `rds describe-db-instances` in ap-south-1 | Allowed (pre-injection) | `available` |
| 6 | `terraform plan` in `envs/dns` with `AWS_PROFILE=responder` | Works | `No changes` |
| 7 | Post-test: guard policy present, no test tag, no policy added to workstation | Unchanged | Confirmed |

## Known limitations

- A second admin-level role exists in the lab account. Remove or scope it down after Phase 1.
- The workstation (admin) identity can still do everything; the lockout is a discipline aid for the simulation, not a security boundary against the operator.
