# Destination bucket for S3 cross-region replication of product uploads.
# The source bucket and the replication rule live in envs/production.

resource "aws_s3_bucket" "uploads_replica" {
  bucket = "${var.project}-uploads-apse1-${data.aws_caller_identity.current.account_id}"
}

resource "aws_s3_bucket_versioning" "uploads_replica" {
  bucket = aws_s3_bucket.uploads_replica.id

  versioning_configuration {
    status = "Enabled" # required on both sides for replication
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "uploads_replica" {
  bucket = aws_s3_bucket.uploads_replica.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "uploads_replica" {
  bucket = aws_s3_bucket.uploads_replica.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}
