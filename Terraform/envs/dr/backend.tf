terraform {
  # In the DR region (ap-southeast-1) so DR and DNS can be planned and applied
  # while Mumbai is down (SIM-1.1 finding, fixed in SIM-1.3). The bucket itself
  # is managed in envs/shared. Production state stays in ap-south-1.
  backend "s3" {
    bucket       = "octabyte-tfstate-apse1-897545289989"
    key          = "dr/terraform.tfstate"
    region       = "ap-southeast-1"
    encrypt      = true
    use_lockfile = true
  }
}
