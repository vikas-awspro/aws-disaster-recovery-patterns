variable "app_name"         { type = string }
variable "primary_region"   { type = string }
variable "secondary_region" { type = string }

variable "hosted_zone_id"          { type = string }
variable "app_dns_name"            { type = string }
variable "primary_alb_dns_name"    { type = string }
variable "primary_alb_zone_id"     { type = string }
variable "secondary_alb_dns_name"  { type = string }
variable "secondary_alb_zone_id"   { type = string }

variable "create_aurora_global"   { type = bool    default = true }
variable "aurora_engine"          { type = string  default = "aurora-postgresql" }
variable "aurora_engine_version"  { type = string  default = "15.4" }
variable "database_name"          { type = string }

variable "drs_source_server_ids" {
  type    = list(string)
  default = []
}

variable "failover_lambda_arn" { type = string }
variable "alerts_sns_arn"      { type = string }

variable "tags" {
  type    = map(string)
  default = {}
}
