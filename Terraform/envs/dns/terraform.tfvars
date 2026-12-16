zone_name = "octabyte-drlab.test"

# Failover routing (SIM-1.3): Mumbai is primary, Singapore takes over
# automatically when Mumbai's /ready health check fails.
primary_target_dns   = "octabyte-production-alb-381232673.ap-south-1.elb.amazonaws.com"
secondary_target_dns = "octabyte-dr-alb-1288712669.ap-southeast-1.elb.amazonaws.com"

# Was 300 s in SIM-1.1 (measured cost: up to 5 extra minutes of RTO).
api_record_ttl = 60
