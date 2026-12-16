terraform {
  # INCIDENT SIM-1.1 (2026-12-16): moved from s3://octabyte-tfstate (ap-south-1),
  # unreachable during the regional outage. State seeded from a pre-incident
  # backup (serial 97). The ap-south-1 copy at dr/terraform.tfstate is now STALE
  # and must not be used. Long-term fix: Scenario 1.3.
  backend "s3" {
    bucket       = "octabyte-tfstate-apse1-897545289989"
    key          = "dr/terraform.tfstate"
    region       = "ap-southeast-1"
    encrypt      = true
    use_lockfile = true
  }
}
