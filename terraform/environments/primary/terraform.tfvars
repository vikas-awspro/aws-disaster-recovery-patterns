primary_region   = "ap-south-1"
secondary_region = "ap-southeast-1"

hosted_zone_id = "Zxxxxxxxxxx"

# Populate after workload ALBs/databases are deployed.
tier0_primary_alb_arns       = []
tier0_secondary_alb_arns     = []
tier0_primary_alb_dns_name   = ""
tier0_secondary_alb_dns_name = ""

tier1_primary_alb_dns_name   = ""
tier1_primary_alb_zone_id    = ""
tier1_secondary_alb_dns_name = ""
tier1_secondary_alb_zone_id  = ""

tier2_cf_template_s3_url = ""

ic_trusted_principals = []
email_subscribers     = []
