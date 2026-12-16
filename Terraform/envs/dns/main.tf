resource "aws_route53_zone" "lab" {
  name    = var.zone_name
  comment = "DR lab public zone (not delegated). Managed by Terraform envs/dns."
}

# Failover routing: Route 53 health checkers probe the primary's /ready (which
# includes a DB check). While it fails, api.<zone> resolves to the secondary.
#
# Failback is automatic too. After promoting the DR database, fence the old
# primary and point primary_target_dns at the DR ALB, otherwise traffic
# returns to a stale database.

resource "aws_route53_health_check" "primary" {
  fqdn              = var.primary_target_dns
  type              = "HTTP"
  port              = 80
  resource_path     = "/ready"
  request_interval  = 30
  failure_threshold = 3

  tags = {
    Name = "api-primary-mumbai-ready"
  }
}

resource "aws_route53_record" "api" {
  zone_id         = aws_route53_zone.lab.zone_id
  name            = "api.${var.zone_name}"
  type            = "CNAME"
  ttl             = var.api_record_ttl
  records         = [var.primary_target_dns]
  set_identifier  = "primary-mumbai"
  health_check_id = aws_route53_health_check.primary.id

  failover_routing_policy {
    type = "PRIMARY"
  }
}

resource "aws_route53_record" "api_secondary" {
  zone_id        = aws_route53_zone.lab.zone_id
  name           = "api.${var.zone_name}"
  type           = "CNAME"
  ttl            = var.api_record_ttl
  records        = [var.secondary_target_dns]
  set_identifier = "secondary-singapore"

  failover_routing_policy {
    type = "SECONDARY"
  }

  depends_on = [aws_route53_record.api]
}
