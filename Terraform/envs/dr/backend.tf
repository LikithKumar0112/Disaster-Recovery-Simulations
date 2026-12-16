terraform {
  # Lives in the DR region so dr and dns can be planned and applied while the
  # primary region is down. The bucket is managed in envs/shared.
  backend "s3" {
    bucket       = "octabyte-tfstate-apse1-897545289989"
    key          = "dr/terraform.tfstate"
    region       = "ap-southeast-1"
    encrypt      = true
    use_lockfile = true
  }
}
