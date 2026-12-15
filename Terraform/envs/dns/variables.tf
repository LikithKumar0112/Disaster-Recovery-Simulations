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

variable "api_target_dns" {
  description = "DNS name of the load balancer currently serving api.<zone>. Changing this is the manual DNS failover step."
  type        = string
}

variable "api_record_ttl" {
  description = "TTL (seconds) of the api record. Resolvers may serve the old answer for up to this long after a change."
  type        = number
  default     = 300
}
