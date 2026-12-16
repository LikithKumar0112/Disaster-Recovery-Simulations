data "aws_caller_identity" "current" {}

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
  db_identifier         = var.db_identifier
  apply_immediately     = var.db_apply_immediately

  # Self-managed master password (see db-secret.tf).
  master_password_wo         = ephemeral.aws_secretsmanager_random_password.db_master.random_password
  master_password_wo_version = var.db_password_version
}

module "ecs" {
  source                 = "../../modules/ecs"
  project                = var.project
  environment            = var.environment
  region                 = var.aws_region
  private_app_subnet_ids = module.network.private_app_subnet_ids
  # Lab cost decision: NAT Gateways are disabled, so tasks run in public subnets
  # with public IPs to reach ECR / Secrets Manager / CloudWatch Logs.
  # Inbound is still restricted to the ALB SG (see modules/security app_from_alb).
  subnet_ids            = module.network.public_subnet_ids
  assign_public_ip      = true
  target_group_arn      = module.alb.target_group_arn
  listener_arn          = module.alb.listener_arn
  app_image             = var.app_image
  app_port              = var.app_port
  app_security_group_id = module.security.app_sg_id
  desired_count         = var.desired_count
  min_capacity          = var.min_capacity
  max_capacity          = var.max_capacity
  task_cpu              = "256"
  task_memory           = "512"
  log_retention_in_days = var.log_retention_days
  db_address            = module.rds.db_address
  db_port               = module.rds.db_port
  db_name               = module.rds.db_name
  # From the secret *version*, so tasks only start once the secret has a value.
  db_secret_arn = aws_secretsmanager_secret_version.db_master.secret_arn

  # ECS Exec, for one-off data operations from inside the VPC (e.g. failback merges).
  enable_execute_command = true
}

module "monitoring" {
  source                  = "../../modules/monitoring"
  project                 = var.project
  environment             = var.environment
  region                  = var.aws_region
  alert_email             = var.alert_email
  alb_arn_suffix          = module.alb.alb_arn_suffix
  ecs_cluster_name        = module.ecs.cluster_name
  ecs_service_name        = module.ecs.service_name
  log_group_name          = module.ecs.log_group_name
  db_instance_identifier  = module.rds.db_instance_identifier
  target_group_arn_suffix = module.alb.target_group_arn_suffix
}


