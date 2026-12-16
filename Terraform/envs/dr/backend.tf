terraform {
  # Same ap-south-1 bucket as every other environment. Deliberate Scenario 1.1
  # trap: the DR environment's state lives in the primary region. Fixed in 1.3.
  backend "s3" {
    bucket       = "octabyte-tfstate"
    key          = "dr/terraform.tfstate"
    region       = "ap-south-1"
    encrypt      = true
    use_lockfile = true
  }
}
