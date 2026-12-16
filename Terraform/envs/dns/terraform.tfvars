zone_name = "octabyte-drlab.test"

# Singapore is the active region and there is no standby, so both records
# target the DR ALB. Normal operation: primary = production ALB.
primary_target_dns   = "octabyte-dr-alb-1288712669.ap-southeast-1.elb.amazonaws.com"
secondary_target_dns = "octabyte-dr-alb-1288712669.ap-southeast-1.elb.amazonaws.com"

# Low TTL so clients follow a failover within about a minute.
api_record_ttl = 60
