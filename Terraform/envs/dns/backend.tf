terraform {
  # Deliberately in ap-south-1, like every other backend in this lab
  # (assignment pack 2.0). This is a known Scenario 1.1 trap: if Mumbai is
  # unavailable, this state cannot be read or locked. Fixed in Scenario 1.3.
  backend "s3" {
    bucket       = "octabyte-tfstate"
    key          = "dns/terraform.tfstate"
    region       = "ap-south-1"
    encrypt      = true
    use_lockfile = true
  }
}
