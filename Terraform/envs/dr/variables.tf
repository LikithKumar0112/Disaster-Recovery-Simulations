variable "project" {
  description = "The name of the project"
  type        = string
}

variable "environment" {
  description = "The environment (e.g., dev, staging, prod)"
  type        = string
}

variable "owner" {
  description = "The owner of the project"
  type        = string
}

variable "aws_region" {
  description = "The AWS region to deploy resources"
  type        = string
}

variable "vpc_cidr" {
  description = "The CIDR block for the VPC"
  type        = string
}

variable "single_nat_gateway" {
  description = "Whether to use a single NAT gateway"
  type        = bool
  default     = false
}

variable "app_port" {
  description = "The port on which the application will run"
  type        = number
  default     = 8080
}

variable "desired_count" {
  description = "The desired number of ECS tasks"
  type        = number
  default     = 2
}

variable "min_capacity" {
  description = "The minimum number of ECS tasks for auto-scaling"
  type        = number
  default     = 2
}

variable "max_capacity" {
  description = "The maximum number of ECS tasks for auto-scaling"
  type        = number
  default     = 6
}

variable "log_retention_days" {
  description = "The number of days to retain logs in CloudWatch"
  type        = number
  default     = 14
}

variable "enable_deletion_protection" {
  description = "Whether to enable deletion protection for the ALB"
  type        = bool
  default     = true
}

variable "db_instance_class" {
  description = "The instance class for the RDS database"
  type        = string
  default     = "db.t3.micro"
}

variable "db_multi_az" {
  description = "Whether to enable Multi-AZ for the RDS database"
  type        = bool
  default     = false
}

variable "db_backup_retention_days" {
  description = "The number of days to retain backups for the RDS database"
  type        = number
  default     = 7
}

variable "db_deletion_protection" {
  description = "Whether to enable deletion protection for the RDS database"
  type        = bool
  default     = true
}

variable "db_skip_final_snapshot" {
  description = "Whether to skip the final snapshot when deleting the RDS database"
  type        = bool
  default     = false
}

variable "alert_email" {
  description = "The email address to receive alerts. Kept out of Git: set it in a local *.auto.tfvars file (gitignored) or via TF_VAR_alert_email."
  type        = string
  sensitive   = true
}

variable "dr_app_stack_enabled" {
  description = "Deploy the DR app tier (ALB, ECS, RDS, monitoring). false = Singapore holds only the VPC, security groups and ECR repo."
  type        = bool
  default     = true
}

variable "db_snapshot_identifier" {
  description = "DB snapshot in this region to restore the DR database from (null = empty database)"
  type        = string
  default     = null
}

variable "db_replicate_source_arn" {
  description = "ARN of the primary DB to replicate (warm standby). null = no replica."
  type        = string
  default     = null
}

variable "db_secret_arn" {
  description = "ARN of the DB credentials secret in this region (replica of the production secret)."
  type        = string
}

variable "db_name" {
  description = "Database name the app connects to (same as production)."
  type        = string
  default     = "mydatabase"
}

variable "app_image_tag" {
  description = "Tag of the replicated production image to run."
  type        = string
}
