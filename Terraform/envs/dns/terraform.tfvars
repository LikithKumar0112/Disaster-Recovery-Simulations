zone_name = "octabyte-drlab.test"

# Primary (Mumbai) ALB. During failover, change this to the Singapore ALB.
api_target_dns = "octabyte-production-alb-381232673.ap-south-1.elb.amazonaws.com"

# 300 s is a typical "nobody thought about it" TTL. Deliberately NOT lowered
# before Scenario 1.1 so its effect on RTO can be measured; lowering it is a
# Scenario 1.3 preventive action.
api_record_ttl = 300
