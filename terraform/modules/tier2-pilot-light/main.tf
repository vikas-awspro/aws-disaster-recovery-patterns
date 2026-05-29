################################################################################
# Tier 2 — Pilot Light
# RTO: ≤ 4 hours  |  RPO: ≤ 1 hour
#
# Only the minimal core runs in DR: AWS Backup vault (cross-region copy),
# AWS DRS replication servers, S3 CRR, pre-deployed VPC. App servers + RDS
# are NOT pre-launched — they're created on demand from DRS + Backup vault
# during activation (DR-Tier2-Activate SSM runbook).
################################################################################

############################
# Backup vault (primary + secondary regions)
############################

resource "aws_kms_key" "backup" {
  description             = "AWS Backup CMK — Tier 2 for ${var.app_name}"
  deletion_window_in_days = 30
  enable_key_rotation     = true
  multi_region            = true   # required for cross-region backup copy
  tags                    = merge(var.tags, { Tier = "2" })
}

resource "aws_backup_vault" "primary" {
  name        = "tier2-${var.app_name}-primary"
  kms_key_arn = aws_kms_key.backup.arn
  tags        = merge(var.tags, { Tier = "2", Role = "primary" })
}

############################
# Backup plan — tag-based selection (TRD §4.2)
# Resources tagged DR-Tier=2 are picked up automatically.
############################

data "aws_iam_policy_document" "backup_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["backup.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "backup" {
  name               = "tier2-${var.app_name}-backup"
  assume_role_policy = data.aws_iam_policy_document.backup_assume.json
  tags               = var.tags
}

resource "aws_iam_role_policy_attachment" "backup_default" {
  role       = aws_iam_role.backup.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForBackup"
}

resource "aws_iam_role_policy_attachment" "backup_restore" {
  role       = aws_iam_role.backup.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForRestores"
}

resource "aws_backup_plan" "tier2" {
  name = "tier2-${var.app_name}-daily"

  rule {
    rule_name         = "daily-with-crr"
    target_vault_name = aws_backup_vault.primary.name
    schedule          = var.backup_schedule    # default 01:00 IST
    lifecycle {
      delete_after = 30
    }

    copy_action {
      destination_vault_arn = var.secondary_vault_arn
      lifecycle {
        delete_after = 7
      }
    }
  }

  advanced_backup_setting {
    backup_options = { WindowsVSS = "enabled" }
    resource_type  = "EC2"
  }

  tags = merge(var.tags, { Tier = "2" })
}

resource "aws_backup_selection" "tier2" {
  name         = "tier2-${var.app_name}-selection"
  plan_id      = aws_backup_plan.tier2.id
  iam_role_arn = aws_iam_role.backup.arn

  selection_tag {
    type  = "STRINGEQUALS"
    key   = "DR-Tier"
    value = "2"
  }
}

############################
# CloudFormation template stored in S3 — used by the activation runbook
# to deploy the EC2 + ALB + ASG stack in the DR region on demand.
# The actual template body is in scripts/tier2-app-stack.yaml and uploaded
# by the env stack (not this module) so the consumer can supply their own.
############################

resource "aws_ssm_parameter" "cf_template_url" {
  name        = "/dr/tier2/${var.app_name}/cf-template-url"
  type        = "String"
  value       = var.cloudformation_template_s3_url
  description = "S3 URL of the CloudFormation template the activation runbook deploys"
  tags        = merge(var.tags, { Tier = "2" })
}

resource "aws_ssm_parameter" "drs_source_server_ids" {
  count       = length(var.drs_source_server_ids) == 0 ? 0 : 1
  name        = "/dr/tier2/${var.app_name}/source-server-ids"
  type        = "StringList"
  value       = join(",", var.drs_source_server_ids)
  description = "AWS DRS source server IDs — consumed by Tier 2 activation SSM doc"
  tags        = merge(var.tags, { Tier = "2" })
}

############################
# Backup job failure alarm
############################

resource "aws_cloudwatch_metric_alarm" "backup_failures" {
  alarm_name          = "tier2-${var.app_name}-backup-failures"
  alarm_description   = "Daily Tier 2 backup job failed — RPO at risk"
  namespace           = "AWS/Backup"
  metric_name         = "NumberOfBackupJobsFailed"
  statistic           = "Sum"
  period              = 86400
  evaluation_periods  = 1
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  dimensions          = { BackupVaultName = aws_backup_vault.primary.name }
  alarm_actions       = [var.alerts_sns_arn]
  tags                = merge(var.tags, { Tier = "2", Severity = "P2" })
}

############################
# Restore-job duration tracking — used to validate the 4-hour RTO during drills
############################

resource "aws_cloudwatch_metric_alarm" "activation_rto_breach" {
  alarm_name          = "tier2-${var.app_name}-activation-rto-breach"
  alarm_description   = "Tier 2 activation duration > 4h — post-incident review required"
  namespace           = "DR"
  metric_name         = "ActivationDuration"
  statistic           = "Maximum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 14400   # 4 hours in seconds
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  dimensions          = { Tier = "2", App = var.app_name }
  alarm_actions       = [var.alerts_sns_arn]
  tags                = merge(var.tags, { Tier = "2", Severity = "P2" })
}
