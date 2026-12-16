resource "aws_route53_zone" "lab" {
  name    = var.zone_name
  comment = "DR lab public zone (not delegated). Managed by Terraform envs/dns."
}

# Automatic DNS failover (SIM-1.3).
#
# Route 53 health checkers probe Mumbai's /ready (which checks the database).
# While it is healthy, api.<zone> answers with the Mumbai ALB (PRIMARY). When it
# fails, Route 53 answers with the Singapore ALB (SECONDARY). No API call,
# Terraform run or person is needed during the outage.
#
# Note: it also fails BACK automatically when Mumbai is healthy again. After the
# DR database has been promoted, Mumbai must be fenced (kept unhealthy) and this
# configuration changed so Singapore is primary, otherwise traffic returns to
# the old database (split brain).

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

# Keeps the address of the old single record, so Terraform deletes the old
# record before creating the failover records (they can't coexist).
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
