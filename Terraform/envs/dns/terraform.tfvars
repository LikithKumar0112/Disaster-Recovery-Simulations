zone_name = "octabyte-drlab.test"

# Currently serving: Mumbai (planned failback after SIM-1.1, 2026-12-16).
# Singapore DR ALB: octabyte-dr-alb-1288712669.ap-southeast-1.elb.amazonaws.com
api_target_dns = "octabyte-production-alb-381232673.ap-south-1.elb.amazonaws.com"

# 300 s is a typical "nobody thought about it" TTL. Deliberately NOT lowered
# before Scenario 1.1 so its effect on RTO can be measured; lowering it is a
# Scenario 1.3 preventive action.
api_record_ttl = 300
