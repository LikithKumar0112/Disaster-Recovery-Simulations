variable "project" {
  description = "The project name"
  type        = string
  default     = "octabyte-assignment"
}

variable "region" {
  description = "The AWS region"
  type        = string
  default     = "ap-south-1"
}

variable "github_organization" {
  description = "The GitHub organization name"
  type        = string
  default     = "LikithKumar0112"
}

variable "github_repository" {
  description = "The GitHub repository name"
  type        = string
  default     = "octabyte-assignment"
}

variable "budget_limits_usd" {
  description = "Monthly cost budget limits in USD (one budget per value)"
  type        = list(number)
  default     = [10, 25]
}

variable "budget_alert_email" {
  description = "Email address that receives budget alerts"
  type        = string
}
