resource "aws_route53_zone" "lab" {
  name    = var.zone_name
  comment = "DR lab public zone (not delegated). Managed by Terraform envs/dns."
}

# Manual-failover record (Scenario 1.1). Scenario 1.3 replaces this with
# Route 53 failover routing + health checks.
resource "aws_route53_record" "api" {
  zone_id = aws_route53_zone.lab.zone_id
  name    = "api.${var.zone_name}"
  type    = "CNAME"
  ttl     = var.api_record_ttl
  records = [var.api_target_dns]
}
