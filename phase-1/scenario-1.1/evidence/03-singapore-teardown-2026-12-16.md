# Evidence: Singapore reset to "empty per runbook" (2026-12-16)

**Status:** Implemented and verified. Pre-injection setup for Scenario 1.1.

The assignment's inherited architecture has an empty DR region ("Infra is fully Terraformed, so just
re-apply in the DR region"). The Singapore app tier built on 2026-12-15 was therefore removed so the
1.1 recovery is a real rebuild from code, not a switch to a pre-built standby (that is Scenario 1.3).

## Code change (`Terraform/envs/dr`)

- New variable `dr_app_stack_enabled`; `alb`, `rds`, `ecs`, `monitoring` modules now use
  `count = var.dr_app_stack_enabled ? 1 : 0`. Set to `false` in `terraform.tfvars`.
- `moved` blocks map existing resources to the new `[0]` addresses. Verified with the switch `true`:
  plan = 0 add / 0 change / 0 destroy (35 address moves only).
- **During 1.1 the responder rebuilds the app tier by setting `dr_app_stack_enabled = true`.**

## Timeline (UTC)

| Time | Action | Result |
|---|---|---|
| 07:52:43 | Manual snapshot `octabyte-dr-db-final-20261216` of the DR DB (the plan had `skip_final_snapshot = true`) | Available 07:55:28 |
| 07:52 | DR ALB access logs copied to `/root/dr-lab/archive/alb-logs-dr-20261216/` (outside Git: contains client IPs) | 288 files |
| 07:55:33 | `terraform apply dr-teardown.tfplan` (35 to destroy) | 34 destroyed; **failed** on the DB subnet group |
| 08:04:56 | Cause: hand-created instance `octabyte-dr-restore-test-v2` was using the Terraform-managed subnet group | See finding below |
| 08:05:09 | Deleted hand-created instances `octabyte-dr-restore-test` (default VPC) and `octabyte-dr-restore-test-v2` (CLI, `--skip-final-snapshot`; both were restores of the retained baseline snapshot) | Deleted 08:06:49 |
| 08:06 | ECR: deleted image `sha256:b3a13fdc...` (tags `dr`, `dr-test-2`) from `octabyte-assignment-dr` | Repo empty |
| ~08:08 | Fresh plan (only the subnet group) and apply | 1 destroyed; DR plan: **No changes** |

## Final state of Singapore

| Item | State |
|---|---|
| RDS instances / ALBs / ECS clusters / Secrets / EIPs | 0 / 0 / 0 / 0 / 0 |
| ECR repo `octabyte-assignment-dr` | Exists, **0 images** |
| VPC `10.30.0.0/16`, subnets, IGW, routes, flow logs, security groups | Kept (no cost; no NAT) |
| Manual snapshots | `octabyte-dr-baseline-20261215`, `octabyte-dr-db-final-20261216` (DR test data, **not** Mumbai production data) |

Mumbai checked afterwards: `/ready` HTTP 200, RDS `available`, deletion protection on.

## Findings (input for the 1.1 RCA)

1. **ClickOps drift blocked a Terraform operation.** Two RDS instances created by hand during the
   2026-12-15 restore test were unknown to Terraform; one depended on a Terraform-managed subnet group,
   so `apply` failed mid-way. This is the assignment's "things someone created by hand and never coded" trap,
   observed for real.
2. **Deleting an ECR image by tag does not delete the image** when it has other tags (`dr-test-2`);
   it had to be deleted by digest.
3. The two snapshots left in Singapore contain DR test data, not production orders. During 1.1 they are
   a realistic distractor: the "best snapshot available in Singapore" must be a copy of the Mumbai data.

## Deliberate consequences for Scenario 1.1

- No container image exists in Singapore; the Mumbai ECR repo will be unreachable. (Expected trap.)
- No DR secret exists; a restored RDS instance needs its credentials handled. (Expected trap.)
