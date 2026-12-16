data "aws_caller_identity" "current" {}

resource "aws_ecr_repository" "dr" {
  name                 = "octabyte-assignment-dr"
  image_tag_mutability = "IMMUTABLE"

  image_scanning_configuration {
    scan_on_push = true
  }

  encryption_configuration {
    encryption_type = "AES256"
  }

  tags = {
    Project     = var.project
    Environment = var.environment
  }
}

# Production images arrive here through ECR replication (envs/production).
# The repository was auto-created by replication and is imported (SIM-1.3).
import {
  to = aws_ecr_repository.app_replica
  id = "octabyte-assignment-ecr-repo"
}

resource "aws_ecr_repository" "app_replica" {
  name                 = "octabyte-assignment-ecr-repo"
  image_tag_mutability = "MUTABLE"

  encryption_configuration {
    encryption_type = "AES256"
  }
}

# AWS-managed RDS key in this region, for the encrypted cross-region replica.
data "aws_kms_alias" "rds" {
  name = "alias/aws/rds"
}

module "network" {
  source             = "../../modules/network"
  project            = var.project
  environment        = var.environment
  vpc_cidr           = var.vpc_cidr
  single_nat_gateway = var.single_nat_gateway
  enable_nat_gateway = false
}

module "security" {
  source      = "../../modules/security"
  project     = var.project
  environment = var.environment
  vpc_id      = module.network.vpc_id
  app_port    = var.app_port
}

module "alb" {
  count = var.dr_app_stack_enabled ? 1 : 0

  source                   = "../../modules/alb"
  project                  = var.project
  environment              = var.environment
  account_id               = data.aws_caller_identity.current.account_id
  vpc_id                   = module.network.vpc_id
  public_subnet_ids        = module.network.public_subnet_ids
  alb_sg_id                = module.security.alb_sg_id
  app_port                 = var.app_port
  enable_delete_protection = var.enable_deletion_protection
}

module "rds" {
  count = var.dr_app_stack_enabled ? 1 : 0

  source                = "../../modules/rds"
  project               = var.project
  environment           = var.environment
  subnet_ids            = module.network.private_db_subnet_ids
  db_sg_id              = module.security.db_sg_id
  instance_class        = var.db_instance_class
  multi_az              = var.db_multi_az
  backup_retention_days = var.db_backup_retention_days
  deletion_protection   = var.db_deletion_protection
  skip_final_snapshot   = var.db_skip_final_snapshot

  # Warm standby: read replica of the Mumbai primary (SIM-1.3).
  # Backup-and-restore fallback: set db_replicate_source_arn = null and
  # db_snapshot_identifier to a production snapshot copied to this region.
  replicate_source_db  = var.db_replicate_source_arn
  rds_managed_password = false # credentials come from the replicated production secret
  kms_key_id           = var.db_replicate_source_arn == null ? null : data.aws_kms_alias.rds.target_key_arn
  snapshot_identifier  = var.db_snapshot_identifier
}

module "ecs" {
  count = var.dr_app_stack_enabled ? 1 : 0

  source                 = "../../modules/ecs"
  project                = var.project
  environment            = var.environment
  region                 = var.aws_region
  private_app_subnet_ids = module.network.private_app_subnet_ids
  subnet_ids             = module.network.public_subnet_ids
  assign_public_ip       = true
  # ECS Exec is used to validate restored databases from inside the VPC.
  enable_execute_command = true
  target_group_arn       = module.alb[0].target_group_arn
  listener_arn           = module.alb[0].listener_arn
  app_image              = "${aws_ecr_repository.app_replica.repository_url}:${var.app_image_tag}"
  app_port               = var.app_port
  app_security_group_id  = module.security.app_sg_id
  desired_count          = var.desired_count
  min_capacity           = var.min_capacity
  max_capacity           = var.max_capacity
  task_cpu               = "256"
  task_memory            = "512"
  log_retention_in_days  = var.log_retention_days
  db_address             = module.rds[0].db_address
  db_port                = module.rds[0].db_port
  db_name                = var.db_name
  # Replica of the production secret (envs/production/db-secret.tf). Passed in
  # as a variable, not read from Mumbai's state, so DR never depends on Mumbai.
  db_secret_arn = var.db_secret_arn
}

module "monitoring" {
  count = var.dr_app_stack_enabled ? 1 : 0

  source                  = "../../modules/monitoring"
  project                 = var.project
  environment             = var.environment
  region                  = var.aws_region
  alert_email             = var.alert_email
  alb_arn_suffix          = module.alb[0].alb_arn_suffix
  ecs_cluster_name        = module.ecs[0].cluster_name
  ecs_service_name        = module.ecs[0].service_name
  log_group_name          = module.ecs[0].log_group_name
  db_instance_identifier  = module.rds[0].db_instance_identifier
  target_group_arn_suffix = module.alb[0].target_group_arn_suffix
}

# The app tier became optional (count) on 2026-12-16. These blocks map the
# existing resources to their new addresses so nothing is recreated.
moved {
  from = module.alb
  to   = module.alb[0]
}

moved {
  from = module.rds
  to   = module.rds[0]
}

moved {
  from = module.ecs
  to   = module.ecs[0]
}

moved {
  from = module.monitoring
  to   = module.monitoring[0]
}
