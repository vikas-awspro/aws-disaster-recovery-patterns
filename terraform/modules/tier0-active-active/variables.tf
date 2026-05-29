variable "app_name"        { type = string }
variable "primary_region"  { type = string }
variable "secondary_region" { type = string }

variable "primary_alb_arns"     { type = list(string) }
variable "secondary_alb_arns"   { type = list(string) }
variable "primary_alb_dns_name" { type = string }
variable "secondary_alb_dns_name" { type = string }

variable "aurora_global_cluster_id" {
  type    = string
  default = ""
}

variable "dynamodb_global_table_names" {
  type    = list(string)
  default = []
}

variable "arc_shift_lambda_arn" { type = string }
variable "alerts_sns_arn"       { type = string }

variable "tags" {
  type    = map(string)
  default = {}
}
