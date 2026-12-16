project     = "octabyte"
environment = "dr"
owner       = "Likith Kumar"

aws_region = "ap-southeast-1"
vpc_cidr   = "10.30.0.0/16"

single_nat_gateway = true

app_port  = 8000
app_image = "REPLACE_WITH_SINGAPORE_ECR_IMAGE_URI"

desired_count = 1
min_capacity  = 1
max_capacity  = 2

log_retention_days = 7

enable_deletion_protection = false

db_instance_class        = "db.t3.micro"
db_multi_az              = false
db_backup_retention_days = 7
db_deletion_protection   = false
db_skip_final_snapshot   = true

alert_email = "Kumar452k@gmail.com"

# Scenario 1.1 (Option 1): Singapore starts "empty per runbook". The responder
# sets this to true during the incident to rebuild the app tier from code.
dr_app_stack_enabled = true

# SIM-1.3 re-test (2026-12-16 14:20 UTC): the replica was PROMOTED, Singapore is now
# the primary. Was: "arn:aws:rds:ap-south-1:897545289989:db:octabyte-production-db-restored"
db_replicate_source_arn = null

# Replica of the production DB secret, and the replicated production image.
db_secret_arn = "arn:aws:secretsmanager:ap-southeast-1:897545289989:secret:octabyte/production/db-master-1dntDi"
app_image_tag = "release-1308051"
