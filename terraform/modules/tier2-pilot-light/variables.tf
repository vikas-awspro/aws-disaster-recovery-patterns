variable "app_name"        { type = string }
variable "primary_region"  { type = string }
variable "secondary_region" { type = string }

variable "backup_schedule" {
  description = "Backup plan cron expression. Default: 01:00 IST (19:30 UTC)."
  type        = string
  default     = "cron(30 19 * * ? *)"
}

variable "secondary_vault_arn" {
  description = "ARN of the secondary-region backup vault (created by the env stack with a separate provider alias)"
  type        = string
}

variable "cloudformation_template_s3_url" {
  description = "S3 URL of the CFN template the activation runbook deploys"
  type        = string
}

variable "drs_source_server_ids" {
  type    = list(string)
  default = []
}

variable "alerts_sns_arn" { type = string }

variable "tags" {
  type    = map(string)
  default = {}
}
