zone_name = "octabyte-drlab.test"

# Currently serving: Singapore (failed over during SIM-1.1, 2026-12-16 10:31 UTC).
# Mumbai ALB: octabyte-production-alb-381232673.ap-south-1.elb.amazonaws.com
# Do NOT point this back at Mumbai until the planned failback (Scenario 1.4).
api_target_dns = "octabyte-dr-alb-1288712669.ap-southeast-1.elb.amazonaws.com"

# 300 s is a typical "nobody thought about it" TTL. Deliberately NOT lowered
# before Scenario 1.1 so its effect on RTO can be measured; lowering it is a
# Scenario 1.3 preventive action.
api_record_ttl = 300
