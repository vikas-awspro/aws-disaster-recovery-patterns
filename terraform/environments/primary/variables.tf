variable "primary_region"   { type = string  default = "ap-south-1" }
variable "secondary_region" { type = string  default = "ap-southeast-1" }

variable "hosted_zone_id" { type = string }

# Pre-existing ALB endpoints in each region — populated after the
# application stack lands. Leave blank during initial bootstrap.
variable "tier0_app_name"                { type = string  default = "payments" }
variable "tier0_primary_alb_arns"        { type = list(string)  default = [] }
variable "tier0_secondary_alb_arns"      { type = list(string)  default = [] }
variable "tier0_primary_alb_dns_name"    { type = string  default = "" }
variable "tier0_secondary_alb_dns_name"  { type = string  default = "" }
variable "tier0_aurora_global_cluster_id" { type = string  default = "" }
variable "tier0_dynamodb_global_tables"  { type = list(string)  default = [] }

variable "tier1_app_name"               { type = string  default = "core-banking" }
variable "tier1_app_dns_name"           { type = string  default = "core-banking.example.com" }
variable "tier1_primary_alb_dns_name"   { type = string  default = "" }
variable "tier1_primary_alb_zone_id"    { type = string  default = "" }
variable "tier1_secondary_alb_dns_name" { type = string  default = "" }
variable "tier1_secondary_alb_zone_id"  { type = string  default = "" }
variable "tier1_database_name"          { type = string  default = "corebanking" }
variable "tier1_drs_source_server_ids"  { type = list(string)  default = [] }

variable "tier2_app_name"             { type = string  default = "risk-analytics" }
variable "tier2_drs_source_server_ids" { type = list(string)  default = [] }
variable "tier2_cf_template_s3_url"   { type = string  default = "" }

variable "ic_trusted_principals"  { type = list(string)  default = [] }
variable "email_subscribers"      { type = list(string)  default = [] }
variable "pagerduty_endpoint"     { type = string  default = ""  sensitive = true }
