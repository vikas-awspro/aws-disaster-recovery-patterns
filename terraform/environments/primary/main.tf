################################################################################
# Primary region (ap-south-1) — wires every DR pattern module together.
# The same Terraform applies a complete DR posture for one workload at each
# tier. Replicate the module blocks per workload to scale to a portfolio.
################################################################################

data "aws_caller_identity" "current" {}

locals {
  common_tags = {
    Project = "aws-disaster-recovery-patterns"
    Region  = "primary"
  }
}

############################
# Monitoring + alerts (shared across all tiers)
############################

module "monitoring" {
  source = "../../modules/monitoring"

  primary_region     = var.primary_region
  secondary_region   = var.secondary_region
  email_subscribers  = var.email_subscribers
  pagerduty_endpoint = var.pagerduty_endpoint
  tags               = local.common_tags
}

############################
# IAM — IC role + failover Lambda role + SSM Automation role
############################

module "iam_dr" {
  source = "../../modules/iam-dr"

  alerts_sns_arn        = module.monitoring.alerts_sns_arn
  ic_trusted_principals = var.ic_trusted_principals
  tags                  = local.common_tags
}

############################
# DR VPC scaffold (primary region)
############################

module "network_primary" {
  source   = "../../modules/network"
  name     = "dr-tools"
  region   = var.primary_region
  vpc_cidr = "10.50.0.0/16"
  tags     = local.common_tags
}

# DR VPC scaffold in the secondary region via the alias provider.
module "network_secondary" {
  source = "../../modules/network"
  providers = { aws = aws.secondary }
  name     = "dr-tools"
  region   = var.secondary_region
  vpc_cidr = "10.51.0.0/16"
  tags     = local.common_tags
}

############################
# Failover Lambda packages — referenced by tier modules
############################

data "archive_file" "arc_shift" {
  type        = "zip"
  source_file = "${path.module}/../../../scripts/lambda_arc_shift.py"
  output_path = "${path.module}/build/arc_shift.zip"
}

resource "aws_lambda_function" "arc_shift" {
  function_name = "dr-arc-traffic-shift"
  role          = module.iam_dr.failover_lambda_role_arn
  handler       = "lambda_arc_shift.handler"
  runtime       = "python3.12"
  filename      = data.archive_file.arc_shift.output_path
  source_code_hash = data.archive_file.arc_shift.output_base64sha256
  timeout       = 60
  memory_size   = 256

  environment {
    variables = {
      ALERTS_TOPIC_ARN = module.monitoring.alerts_sns_arn
    }
  }
  tags = local.common_tags
}

resource "aws_lambda_permission" "arc_shift_cw" {
  statement_id  = "AllowCloudWatchAlarmInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.arc_shift.function_name
  principal     = "lambda.alarms.cloudwatch.amazonaws.com"
}

data "archive_file" "tier1_failover" {
  type        = "zip"
  source_file = "${path.module}/../../../scripts/lambda_tier1_failover_trigger.py"
  output_path = "${path.module}/build/tier1_failover_trigger.zip"
}

resource "aws_lambda_function" "tier1_failover" {
  function_name = "dr-tier1-failover-trigger"
  role          = module.iam_dr.failover_lambda_role_arn
  handler       = "lambda_tier1_failover_trigger.handler"
  runtime       = "python3.12"
  filename      = data.archive_file.tier1_failover.output_path
  source_code_hash = data.archive_file.tier1_failover.output_base64sha256
  timeout       = 60
  memory_size   = 256

  environment {
    variables = {
      AUTOMATION_DOC = "DR-Tier1-Failover"
      AUTOMATION_ROLE_ARN = module.iam_dr.ssm_automation_role_arn
      ALERTS_TOPIC_ARN = module.monitoring.alerts_sns_arn
    }
  }
  tags = local.common_tags
}

resource "aws_lambda_permission" "tier1_failover_cw" {
  statement_id  = "AllowCloudWatchAlarmInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.tier1_failover.function_name
  principal     = "lambda.alarms.cloudwatch.amazonaws.com"
}

############################
# Tier 0 — active/active for the payments workload
############################

module "tier0_payments" {
  source = "../../modules/tier0-active-active"
  count  = var.tier0_primary_alb_dns_name == "" ? 0 : 1

  app_name         = var.tier0_app_name
  primary_region   = var.primary_region
  secondary_region = var.secondary_region

  primary_alb_arns        = var.tier0_primary_alb_arns
  secondary_alb_arns      = var.tier0_secondary_alb_arns
  primary_alb_dns_name    = var.tier0_primary_alb_dns_name
  secondary_alb_dns_name  = var.tier0_secondary_alb_dns_name

  aurora_global_cluster_id     = var.tier0_aurora_global_cluster_id
  dynamodb_global_table_names  = var.tier0_dynamodb_global_tables

  arc_shift_lambda_arn = aws_lambda_function.arc_shift.arn
  alerts_sns_arn       = module.monitoring.alerts_sns_arn

  tags = local.common_tags
}

############################
# Tier 1 — warm standby for the core banking workload
############################

module "tier1_corebanking" {
  source = "../../modules/tier1-warm-standby"
  count  = var.tier1_primary_alb_dns_name == "" ? 0 : 1

  app_name         = var.tier1_app_name
  primary_region   = var.primary_region
  secondary_region = var.secondary_region

  hosted_zone_id           = var.hosted_zone_id
  app_dns_name             = var.tier1_app_dns_name
  primary_alb_dns_name     = var.tier1_primary_alb_dns_name
  primary_alb_zone_id      = var.tier1_primary_alb_zone_id
  secondary_alb_dns_name   = var.tier1_secondary_alb_dns_name
  secondary_alb_zone_id    = var.tier1_secondary_alb_zone_id

  database_name           = var.tier1_database_name
  drs_source_server_ids   = var.tier1_drs_source_server_ids

  failover_lambda_arn = aws_lambda_function.tier1_failover.arn
  alerts_sns_arn      = module.monitoring.alerts_sns_arn

  tags = local.common_tags
}

############################
# Tier 2 — pilot light for the risk analytics workload
############################

# Tier 2's secondary-region vault is created here (via alias provider) and
# its ARN is passed into the module that lives in the primary region.
resource "aws_kms_key" "tier2_secondary_backup" {
  provider                = aws.secondary
  description             = "AWS Backup CMK — Tier 2 secondary"
  deletion_window_in_days = 30
  enable_key_rotation     = true
  multi_region            = true
  tags                    = local.common_tags
}

resource "aws_backup_vault" "tier2_secondary" {
  provider     = aws.secondary
  name         = "tier2-${var.tier2_app_name}-dr"
  kms_key_arn  = aws_kms_key.tier2_secondary_backup.arn
  tags         = merge(local.common_tags, { Role = "tier2-dr-vault" })
}

module "tier2_risk_analytics" {
  source = "../../modules/tier2-pilot-light"
  count  = var.tier2_cf_template_s3_url == "" ? 0 : 1

  app_name         = var.tier2_app_name
  primary_region   = var.primary_region
  secondary_region = var.secondary_region

  secondary_vault_arn            = aws_backup_vault.tier2_secondary.arn
  cloudformation_template_s3_url = var.tier2_cf_template_s3_url
  drs_source_server_ids          = var.tier2_drs_source_server_ids

  alerts_sns_arn = module.monitoring.alerts_sns_arn
  tags           = local.common_tags
}

############################
# SSM Automation documents — failover runbooks
############################

resource "aws_ssm_document" "tier0_traffic_shift" {
  name            = "DR-Tier0-TrafficShift"
  document_type   = "Automation"
  document_format = "YAML"
  content         = file("${path.module}/../../../ssm-documents/tier0-traffic-shift.yml")
  tags            = local.common_tags
}

resource "aws_ssm_document" "tier1_failover" {
  name            = "DR-Tier1-Failover"
  document_type   = "Automation"
  document_format = "YAML"
  content         = file("${path.module}/../../../ssm-documents/tier1-failover.yml")
  tags            = local.common_tags
}

resource "aws_ssm_document" "tier2_activate" {
  name            = "DR-Tier2-Activate"
  document_type   = "Automation"
  document_format = "YAML"
  content         = file("${path.module}/../../../ssm-documents/tier2-activate.yml")
  tags            = local.common_tags
}

############################
# Outputs
############################

output "dr_dashboard_name"     { value = module.monitoring.dashboard_name }
output "alerts_sns_arn"        { value = module.monitoring.alerts_sns_arn }
output "ic_role_arn"           { value = module.iam_dr.incident_commander_role_arn }
output "failover_lambda_role"  { value = module.iam_dr.failover_lambda_role_arn }
output "ssm_automation_role"   { value = module.iam_dr.ssm_automation_role_arn }

output "tier0_global_accelerator_dns" {
  value = try(module.tier0_payments[0].global_accelerator_dns_name, null)
}
output "tier0_global_accelerator_ips" {
  value = try(module.tier0_payments[0].global_accelerator_static_ips, [])
}
output "tier0_arc_cluster_arn" {
  value = try(module.tier0_payments[0].arc_cluster_arn, null)
}

output "tier1_global_cluster_id" {
  value = try(module.tier1_corebanking[0].global_cluster_id, null)
}

output "tier2_primary_vault_arn" {
  value = try(module.tier2_risk_analytics[0].primary_vault_arn, null)
}
output "tier2_secondary_vault_arn" {
  value = aws_backup_vault.tier2_secondary.arn
}

output "ssm_documents" {
  value = {
    tier0 = aws_ssm_document.tier0_traffic_shift.name
    tier1 = aws_ssm_document.tier1_failover.name
    tier2 = aws_ssm_document.tier2_activate.name
  }
}
