# Evidence: DR Terraform state moved to S3 (2026-12-16)

**Status:** Implemented and verified. No infrastructure changed.

| Item | Value |
|---|---|
| Before | Local file `Terraform/envs/dr/terraform.tfstate` (serial 97, 64 resources), workstation disk only |
| After | `s3://octabyte-tfstate/dr/terraform.tfstate` (ap-south-1, SSE AES256, `use_lockfile = true`) |
| Backup | `/root/tfstate-backups/dr-pre-s3-migration-20261216T073252Z.tfstate` (outside repo) |
| Method | `terraform init -migrate-state -force-copy` at 07:33 UTC |

## Verification

- Deep comparison of backup vs. S3 state: identical resource addresses (64), identical instance data for every resource, identical outputs.
- `terraform plan -detailed-exitcode`: **No changes** (run before and after renaming the old local files).
- Terraform assigned the S3 copy a new lineage and serial 1. Contents are unaffected; restoring the pre-migration backup would require `terraform state push -force`.
- Old local files renamed to `*.pre-s3-migration` (gitignored) so they cannot be used accidentally.

## Why this matters for Scenario 1.1

This removes the single-copy risk of a local state file, and it makes the DR environment depend on the
primary region exactly as the assignment's inherited architecture does ("the state backend sits in
ap-south-1, deliberately"). During the injected outage the responder cannot read this state:
that is one of the expected hidden-dependency traps. The region-independent backend is a
Scenario 1.3 preventive action.
