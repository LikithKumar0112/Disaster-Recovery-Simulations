zone_name = "octabyte-drlab.test"

# After the SIM-1.3 re-test (2026-12-16): the Singapore replica was promoted and is
# the primary; Mumbai is fenced. There is NO standby until a planned failback
# re-creates one, so both records point at Singapore (never at the fenced Mumbai,
# which would mean split brain). Before the re-test:
#   primary   = octabyte-production-alb-381232673.ap-south-1.elb.amazonaws.com
#   secondary = octabyte-dr-alb-1288712669.ap-southeast-1.elb.amazonaws.com
primary_target_dns   = "octabyte-dr-alb-1288712669.ap-southeast-1.elb.amazonaws.com"
secondary_target_dns = "octabyte-dr-alb-1288712669.ap-southeast-1.elb.amazonaws.com"

# Was 300 s in SIM-1.1 (measured cost: up to 5 extra minutes of RTO).
api_record_ttl = 60
