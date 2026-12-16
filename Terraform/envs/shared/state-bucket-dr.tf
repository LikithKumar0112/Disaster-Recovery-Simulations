# Terraform state bucket in the DR region (ap-southeast-1).
#
# Holds the state for envs/dr and envs/dns, so the DR side can be planned and
# applied while Mumbai is down. It was created by hand during SIM-1.1 and is
# imported here (SIM-1.3). Managed from envs/shared, whose state is in Mumbai:
# that is fine because during an outage we only *use* this bucket, we never
# need to change it.

provider "aws" {
  alias  = "dr"
  region = "ap-southeast-1"

  default_tags {
    tags = {
      Project     = var.project
      environment = "shared"
      managed_by  = "Terraform"
    }
  }
}

locals {
  dr_state_bucket = "octabyte-tfstate-apse1-897545289989"
}

import {
  to = aws_s3_bucket.tfstate_dr
  id = local.dr_state_bucket
}

import {
  to = aws_s3_bucket_versioning.tfstate_dr
  id = local.dr_state_bucket
}

import {
  to = aws_s3_bucket_server_side_encryption_configuration.tfstate_dr
  id = local.dr_state_bucket
}

import {
  to = aws_s3_bucket_public_access_block.tfstate_dr
  id = local.dr_state_bucket
}

import {
  to = aws_s3_bucket_ownership_controls.tfstate_dr
  id = local.dr_state_bucket
}

resource "aws_s3_bucket" "tfstate_dr" {
  provider = aws.dr
  bucket   = local.dr_state_bucket

  tags = {
    Purpose   = "terraform-state-dr-region"
    CreatedBy = "incident-SIM-1.1-manual"
  }

  # Losing this bucket means losing the DR and DNS state.
  lifecycle {
    prevent_destroy = true
  }
}

# Versioning lets us roll back a bad state write.
resource "aws_s3_bucket_versioning" "tfstate_dr" {
  provider = aws.dr
  bucket   = aws_s3_bucket.tfstate_dr.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "tfstate_dr" {
  provider = aws.dr
  bucket   = aws_s3_bucket.tfstate_dr.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "tfstate_dr" {
  provider = aws.dr
  bucket   = aws_s3_bucket.tfstate_dr.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "tfstate_dr" {
  provider = aws.dr
  bucket   = aws_s3_bucket.tfstate_dr.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

# Keep old state versions for 90 days, then expire them (new, not imported).
resource "aws_s3_bucket_lifecycle_configuration" "tfstate_dr" {
  provider = aws.dr
  bucket   = aws_s3_bucket.tfstate_dr.id

  rule {
    id     = "expire-old-state-versions"
    status = "Enabled"

    filter {}

    noncurrent_version_expiration {
      noncurrent_days = 90
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }

  depends_on = [aws_s3_bucket_versioning.tfstate_dr]
}
