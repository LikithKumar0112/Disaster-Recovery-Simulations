variable "project" {
  description = "Project name"
  type        = string
  default     = "octabyte"
}

variable "owner" {
  description = "Owner tag"
  type        = string
  default     = "Likith Kumar"
}

variable "zone_name" {
  description = "Public hosted zone for the lab. Not delegated from any registrar (no paid domain); query its name servers directly with dig @<ns>."
  type        = string
}

variable "primary_target_dns" {
  description = "ALB DNS name of the primary region. Also the target of the Route 53 health check."
  type        = string
}

variable "secondary_target_dns" {
  description = "ALB DNS name of the DR region, served when the primary health check fails."
  type        = string
}

variable "api_record_ttl" {
  description = "TTL (seconds) of the api records. Resolvers may serve the old answer for up to this long after a failover."
  type        = number
  default     = 60
}
