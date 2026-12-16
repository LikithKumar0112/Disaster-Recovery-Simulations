output "zone_id" {
  value = aws_route53_zone.lab.zone_id
}

output "name_servers" {
  description = "Authoritative name servers. Use: dig @<ns> api.<zone> CNAME"
  value       = aws_route53_zone.lab.name_servers
}

output "api_fqdn" {
  value = aws_route53_record.api.fqdn
}
