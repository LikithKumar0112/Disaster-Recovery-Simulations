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
  description = "Email address that receives budget alerts. Kept out of Git: set it in a local *.auto.tfvars file (gitignored) or via TF_VAR_budget_alert_email."
  type        = string
  sensitive   = true
}

variable "responder_trusted_role_arns" {
  description = "IAM role ARNs allowed to assume the incident-responder role (the lab workstation)"
  type        = list(string)
}
