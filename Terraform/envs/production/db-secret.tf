# Database master credentials, managed by us (not by RDS).
#
# Why: RDS does not support read replicas when the source uses an RDS-managed
# master password, and an RDS-managed secret exists only in the primary region.
# Here the secret is replicated to the DR region, so the credentials are there
# when the DR replica is promoted (SIM-1.1 finding).
#
# The password is generated as an ephemeral value and written with write-only
# arguments: it never appears in the Terraform plan or state. To rotate it,
# bump var.db_password_version.

ephemeral "aws_secretsmanager_random_password" "db_master" {
  password_length     = 32
  exclude_punctuation = true
}

resource "aws_secretsmanager_secret" "db_master" {
  name                    = "${var.project}/${var.environment}/db-master"
  description             = "Master credentials for the ${var.environment} RDS instance (replicated to DR)"
  recovery_window_in_days = 7

  replica {
    region = var.dr_region
  }
}

resource "aws_secretsmanager_secret_version" "db_master" {
  secret_id = aws_secretsmanager_secret.db_master.id
  secret_string_wo = jsonencode({
    username = module.rds.db_username
    password = ephemeral.aws_secretsmanager_random_password.db_master.random_password
  })
  secret_string_wo_version = var.db_password_version
}
