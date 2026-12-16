# Scenario 1.1 fault injection

Simulates a full ap-south-1 (Mumbai) outage, following assignment pack section 9.1.

| File | Purpose |
|---|---|
| `inject-region-outage.sh` | Scales the Mumbai ECS service to 0, stops Mumbai RDS, and denies the responder role all actions in ap-south-1 |
| `restore-region.sh` | Reverses the injection (abort, or failback in Scenario 1.4) |
| `region-deny-policy.json` | The `SimulateRegionOutage` deny policy from the assignment pack |
| `injection.log` | Created on first run; UTC timestamps of every injection/restore step (evidence) |

## Usage

Both scripts run as the **admin** identity (they refuse to run as the responder) and ask for confirmation.

```bash
unset AWS_PROFILE
./inject-region-outage.sh        # type: inject
export AWS_PROFILE=responder     # work only as the responder from here on
```

## Notes

- ECS uses Application Auto Scaling (min 2), so the script sets min/max to 0 before setting the desired count; otherwise autoscaling would bring the tasks back. This is the Fargate equivalent of "scale the ASG to min 0, max 0, desired 0".
- Nothing is deleted. RDS keeps deletion protection. **AWS automatically starts a stopped RDS instance after 7 days**, which is a split-brain risk if Singapore is serving traffic by then.
- The injection causes Terraform drift in `envs/production` (autoscaling limits, desired count). This is expected; `restore-region.sh` puts the values back.
- The responder cannot remove the deny policy: the role has an explicit Deny on modifying itself (see `Terraform/envs/shared`).
