project     = "octabyte"
environment = "production"
owner       = "Likith Kumar"
aws_region  = "ap-south-1"

vpc_cidr           = "10.20.0.0/16"
single_nat_gateway = false
app_port           = 8000
app_image          = "897545289989.dkr.ecr.ap-south-1.amazonaws.com/octabyte-assignment-ecr-repo:1308051"
# FENCED after SIM-1.3 (2026-12-16): Singapore was promoted and is the primary.
# Mumbai app stays at 0 so it can never take writes. Normal values: 2 / 2 / 6.
# Restore only as part of a planned failback.
desired_count      = 0
min_capacity       = 0
max_capacity       = 0
log_retention_days = 30

db_instance_class        = "db.t3.micro"
db_multi_az              = false
db_backup_retention_days = 7
db_deletion_protection   = true
db_skip_final_snapshot   = false

enable_deletion_protection = false

db_identifier = "octabyte-production-db-restored"

alert_email = "likith04kumar@gmail.com"

# Set to true only for a deliberate, approved RDS change that must not wait for
# the maintenance window (used once on 2026-12-15 to enable backups/PITR).
db_apply_immediately = false
