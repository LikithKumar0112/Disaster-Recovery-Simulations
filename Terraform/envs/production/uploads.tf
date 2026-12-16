# Product uploads (images), replicated to the DR region.
# Destination bucket: envs/dr/uploads-replica.tf (passed in by name, not read
# from DR state).

locals {
  uploads_dr_bucket_arn = "arn:aws:s3:::${var.project}-uploads-apse1-${data.aws_caller_identity.current.account_id}"
}

resource "aws_s3_bucket" "uploads" {
  bucket = "${var.project}-uploads-aps1-${data.aws_caller_identity.current.account_id}"
}

resource "aws_s3_bucket_versioning" "uploads" {
  bucket = aws_s3_bucket.uploads.id

  versioning_configuration {
    status = "Enabled" # required for replication, and lets us undo deletes
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "uploads" {
  bucket = aws_s3_bucket.uploads.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "uploads" {
  bucket = aws_s3_bucket.uploads.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Role S3 assumes to copy objects to the DR bucket.
data "aws_iam_policy_document" "uploads_replication_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["s3.amazonaws.com"]
    }
  }
}

data "aws_iam_policy_document" "uploads_replication" {
  statement {
    actions   = ["s3:GetReplicationConfiguration", "s3:ListBucket"]
    resources = [aws_s3_bucket.uploads.arn]
  }

  statement {
    actions = [
      "s3:GetObjectVersionForReplication",
      "s3:GetObjectVersionAcl",
      "s3:GetObjectVersionTagging",
    ]
    resources = ["${aws_s3_bucket.uploads.arn}/*"]
  }

  statement {
    actions   = ["s3:ReplicateObject", "s3:ReplicateDelete", "s3:ReplicateTags"]
    resources = ["${local.uploads_dr_bucket_arn}/*"]
  }
}

resource "aws_iam_role" "uploads_replication" {
  name               = "${var.project}-${var.environment}-uploads-replication"
  assume_role_policy = data.aws_iam_policy_document.uploads_replication_assume.json
}

resource "aws_iam_role_policy" "uploads_replication" {
  name   = "replicate-uploads-to-dr"
  role   = aws_iam_role.uploads_replication.id
  policy = data.aws_iam_policy_document.uploads_replication.json
}

resource "aws_s3_bucket_replication_configuration" "uploads" {
  bucket = aws_s3_bucket.uploads.id
  role   = aws_iam_role.uploads_replication.arn

  rule {
    id     = "uploads-to-dr"
    status = "Enabled"

    filter {}

    # Deletes (delete markers) are replicated too, so DR shows the same view
    # after failover. Note: this means replication does NOT protect against a
    # bad delete; versioning does (Scenario 1.2).
    delete_marker_replication {
      status = "Enabled"
    }

    destination {
      bucket        = local.uploads_dr_bucket_arn
      storage_class = "STANDARD"
    }
  }

  depends_on = [aws_s3_bucket_versioning.uploads]
}
