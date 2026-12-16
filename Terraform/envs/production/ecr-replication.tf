# Copy every image pushed to the app repository into the DR region.
# Replication only applies to pushes made after this exists: images that were
# already in the repository are NOT copied (re-push the current tag once).

resource "aws_ecr_replication_configuration" "to_dr" {
  replication_configuration {
    rule {
      destination {
        region      = var.dr_region
        registry_id = data.aws_caller_identity.current.account_id
      }

      repository_filter {
        filter      = "octabyte-assignment-ecr-repo"
        filter_type = "PREFIX_MATCH"
      }
    }
  }
}
