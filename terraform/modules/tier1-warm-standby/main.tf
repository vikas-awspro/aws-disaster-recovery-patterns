################################################################################
# Tier 1 — Warm Standby
# RTO: ≤ 15 minutes  |  RPO: ≤ 1 minute
#
# Active primary in `primary_region`. DR region runs warm at 50% capacity.
# On failover: Aurora Global DB promoted, DRS instances launched at full
# capacity, ECS scaled from 50% → 100%, Route 53 weight flips.
# Drives the DR-Tier1-Failover SSM Automation runbook.
################################################################################

############################
# Aurora Global Database (TRD §3.2)
############################

resource "aws_rds_global_cluster" "this" {
  count                     = var.create_aurora_global ? 1 : 0
  global_cluster_identifier = "${var.app_name}-global"
  engine                    = var.aurora_engine
  engine_version            = var.aurora_engine_version
  database_name             = var.database_name
  storage_encrypted         = true
}

############################
# Route 53 — health-check-based failover record (TRD §3.3)
############################

resource "aws_route53_health_check" "primary" {
  fqdn              = var.primary_alb_dns_name
  port              = 443
  type              = "HTTPS"
  resource_path     = "/health"
  failure_threshold = 3
  request_interval  = 10        # detection within 30 s
  measure_latency   = true
  enable_sni        = true

  cloudwatch_alarm_name           = aws_cloudwatch_metric_alarm.health_check_failover.alarm_name
  cloudwatch_alarm_region         = var.primary_region
  insufficient_data_health_status = "Unhealthy"

  tags = merge(var.tags, { Tier = "1", Region = var.primary_region })
}

resource "aws_route53_record" "primary" {
  zone_id        = var.hosted_zone_id
  name           = var.app_dns_name
  type           = "A"
  health_check_id = aws_route53_health_check.primary.id
  set_identifier  = "primary"
  failover_routing_policy { type = "PRIMARY" }

  alias {
    name                   = var.primary_alb_dns_name
    zone_id                = var.primary_alb_zone_id
    evaluate_target_health = true
  }
}

resource "aws_route53_record" "secondary" {
  zone_id        = var.hosted_zone_id
  name           = var.app_dns_name
  type           = "A"
  set_identifier = "secondary"
  failover_routing_policy { type = "SECONDARY" }

  alias {
    name                   = var.secondary_alb_dns_name
    zone_id                = var.secondary_alb_zone_id
    evaluate_target_health = false   # secondary is warm; HC fires on primary only
  }
}

############################
# CloudWatch alarm — triggers the SSM Automation (TRD §3.3 step 1)
############################

resource "aws_cloudwatch_metric_alarm" "health_check_failover" {
  alarm_name          = "tier1-${var.app_name}-failover-trigger"
  alarm_description   = "Route 53 primary health check failing — SSM Automation triggered"
  namespace           = "AWS/Route53"
  metric_name         = "HealthCheckStatus"
  statistic           = "Minimum"
  period              = 10
  evaluation_periods  = 3
  threshold           = 1
  comparison_operator = "LessThanThreshold"
  treat_missing_data  = "breaching"
  dimensions          = { HealthCheckId = aws_route53_health_check.primary.id }
  alarm_actions       = [var.failover_lambda_arn, var.alerts_sns_arn]
  tags                = merge(var.tags, { Tier = "1", Severity = "P1" })
}

############################
# Aurora replication lag — early-warning before RPO threatened
############################

resource "aws_cloudwatch_metric_alarm" "aurora_replication_lag" {
  count               = var.create_aurora_global ? 1 : 0
  alarm_name          = "tier1-${var.app_name}-aurora-lag"
  alarm_description   = "Aurora Global DB replication lag > 5s for 5 min — RPO at risk"
  namespace           = "AWS/RDS"
  metric_name         = "AuroraGlobalDBReplicationLag"
  statistic           = "Average"
  period              = 60
  evaluation_periods  = 5
  threshold           = 5000
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  dimensions          = { DBClusterIdentifier = "${var.app_name}-${var.primary_region}" }
  alarm_actions       = [var.alerts_sns_arn]
  tags                = merge(var.tags, { Tier = "1", Severity = "P2" })
}

############################
# Failover duration metric alarm — fires if a real failover exceeds 15 min RTO
############################

resource "aws_cloudwatch_metric_alarm" "rto_breach" {
  alarm_name          = "tier1-${var.app_name}-rto-breach"
  alarm_description   = "Tier 1 failover duration > 15 min — post-incident review required"
  namespace           = "DR"
  metric_name         = "FailoverDuration"
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 1
  threshold           = 900   # 15 min in seconds
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  dimensions          = { Tier = "1", App = var.app_name }
  alarm_actions       = [var.alerts_sns_arn]
  tags                = merge(var.tags, { Tier = "1", Severity = "P2" })
}

############################
# AWS DRS source server tracking (informational — actual replication agents
# install on the source EC2s via SSM/manual)
############################

resource "aws_ssm_parameter" "drs_source_server_ids" {
  count       = length(var.drs_source_server_ids) == 0 ? 0 : 1
  name        = "/dr/tier1/${var.app_name}/source-server-ids"
  type        = "StringList"
  value       = join(",", var.drs_source_server_ids)
  description = "AWS DRS source server IDs — consumed by Tier 1 failover SSM doc"
  tags        = merge(var.tags, { Tier = "1" })
}
