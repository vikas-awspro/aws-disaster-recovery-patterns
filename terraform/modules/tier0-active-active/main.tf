################################################################################
# Tier 0 — Multi-Site Active/Active
# RTO: 0 minutes (no failover)  |  RPO: < 1 second
#
# Both regions serve 50/50 production traffic. Global Accelerator handles
# anycast routing; Route 53 ARC orchestrates safety-rule-protected traffic
# shifts; Aurora Global DB + DynamoDB Global Tables + Redis Global Datastore
# provide the data plane.
#
# This module is the *control-plane and routing* layer. The data tier and
# compute tier are provisioned by their respective modules and referenced
# here via ARN inputs — keeps the module composable across workload types.
################################################################################

############################
# Global Accelerator (TRD §2.3)
############################

resource "aws_globalaccelerator_accelerator" "this" {
  name            = "tier0-${var.app_name}"
  ip_address_type = "IPV4"
  enabled         = true
  tags            = merge(var.tags, { Tier = "0", App = var.app_name })
}

resource "aws_globalaccelerator_listener" "https" {
  accelerator_arn = aws_globalaccelerator_accelerator.this.id
  client_affinity = "NONE"
  protocol        = "TCP"
  port_range {
    from_port = 443
    to_port   = 443
  }
}

# Two endpoint groups — one per region, each at 50% traffic dial.
resource "aws_globalaccelerator_endpoint_group" "primary" {
  listener_arn  = aws_globalaccelerator_listener.https.id
  endpoint_group_region = var.primary_region
  traffic_dial_percentage = 50
  health_check_port             = 443
  health_check_protocol         = "HTTPS"
  health_check_path             = "/health"
  health_check_interval_seconds = 10
  threshold_count               = 2

  dynamic "endpoint_configuration" {
    for_each = var.primary_alb_arns
    content {
      endpoint_id                    = endpoint_configuration.value
      weight                         = 100
      client_ip_preservation_enabled = true
    }
  }
}

resource "aws_globalaccelerator_endpoint_group" "secondary" {
  listener_arn  = aws_globalaccelerator_listener.https.id
  endpoint_group_region = var.secondary_region
  traffic_dial_percentage = 50
  health_check_port             = 443
  health_check_protocol         = "HTTPS"
  health_check_path             = "/health"
  health_check_interval_seconds = 10
  threshold_count               = 2

  dynamic "endpoint_configuration" {
    for_each = var.secondary_alb_arns
    content {
      endpoint_id                    = endpoint_configuration.value
      weight                         = 100
      client_ip_preservation_enabled = true
    }
  }
}

############################
# Route 53 Application Recovery Controller (TRD §2.2)
############################

resource "aws_route53recoverycontrolconfig_cluster" "this" {
  name = "tier0-${var.app_name}-cluster"
  tags = merge(var.tags, { Tier = "0" })
}

resource "aws_route53recoverycontrolconfig_control_panel" "this" {
  cluster_arn = aws_route53recoverycontrolconfig_cluster.this.arn
  name        = "${var.app_name}-control-panel"
}

# One routing control per region.
resource "aws_route53recoverycontrolconfig_routing_control" "primary" {
  cluster_arn       = aws_route53recoverycontrolconfig_cluster.this.arn
  control_panel_arn = aws_route53recoverycontrolconfig_control_panel.this.arn
  name              = "${var.app_name}-${var.primary_region}"
}

resource "aws_route53recoverycontrolconfig_routing_control" "secondary" {
  cluster_arn       = aws_route53recoverycontrolconfig_cluster.this.arn
  control_panel_arn = aws_route53recoverycontrolconfig_control_panel.this.arn
  name              = "${var.app_name}-${var.secondary_region}"
}

# Safety rule — MinPercentageOfHealthyCells = 1. Prevents both routing
# controls being OFF simultaneously (would route 0% traffic to both regions).
resource "aws_route53recoverycontrolconfig_safety_rule" "min_healthy" {
  name              = "${var.app_name}-min-healthy"
  control_panel_arn = aws_route53recoverycontrolconfig_control_panel.this.arn
  wait_period_ms    = 5000

  assertion_rule {
    asserted_controls = [
      aws_route53recoverycontrolconfig_routing_control.primary.arn,
      aws_route53recoverycontrolconfig_routing_control.secondary.arn,
    ]
    threshold         = 1     # at least one routing control must be ON
    inverted          = false
    type              = "ATLEAST"
  }
}

############################
# Health checks — Route 53 health checks on each ALB
############################

resource "aws_route53_health_check" "primary" {
  fqdn              = var.primary_alb_dns_name
  port              = 443
  type              = "HTTPS"
  resource_path     = "/health"
  failure_threshold = 2
  request_interval  = 10
  measure_latency   = true
  enable_sni        = true
  tags              = merge(var.tags, { Tier = "0", Region = var.primary_region })
}

resource "aws_route53_health_check" "secondary" {
  fqdn              = var.secondary_alb_dns_name
  port              = 443
  type              = "HTTPS"
  resource_path     = "/health"
  failure_threshold = 2
  request_interval  = 10
  measure_latency   = true
  enable_sni        = true
  tags              = merge(var.tags, { Tier = "0", Region = var.secondary_region })
}

############################
# CloudWatch alarms — drive the automated traffic-shift Lambda
############################

resource "aws_cloudwatch_metric_alarm" "primary_unhealthy" {
  alarm_name          = "tier0-${var.app_name}-primary-unhealthy"
  alarm_description   = "Primary region health check failing — EventBridge will trigger ARC shift"
  namespace           = "AWS/Route53"
  metric_name         = "HealthCheckStatus"
  statistic           = "Minimum"
  period              = 10
  evaluation_periods  = 2
  threshold           = 1
  comparison_operator = "LessThanThreshold"
  treat_missing_data  = "breaching"
  dimensions          = { HealthCheckId = aws_route53_health_check.primary.id }
  alarm_actions       = [var.arc_shift_lambda_arn]
  tags                = merge(var.tags, { Tier = "0", Region = var.primary_region })
}

resource "aws_cloudwatch_metric_alarm" "secondary_unhealthy" {
  alarm_name          = "tier0-${var.app_name}-secondary-unhealthy"
  alarm_description   = "Secondary region health check failing — EventBridge will trigger ARC shift"
  namespace           = "AWS/Route53"
  metric_name         = "HealthCheckStatus"
  statistic           = "Minimum"
  period              = 10
  evaluation_periods  = 2
  threshold           = 1
  comparison_operator = "LessThanThreshold"
  treat_missing_data  = "breaching"
  dimensions          = { HealthCheckId = aws_route53_health_check.secondary.id }
  alarm_actions       = [var.arc_shift_lambda_arn]
  tags                = merge(var.tags, { Tier = "0", Region = var.secondary_region })
}

# Aurora Global DB cross-region replication lag — TRD §2.4 SLA < 1 second.
resource "aws_cloudwatch_metric_alarm" "aurora_replication_lag" {
  count               = var.aurora_global_cluster_id == "" ? 0 : 1
  alarm_name          = "tier0-${var.app_name}-aurora-lag"
  alarm_description   = "Aurora Global DB replication lag > 1000ms — P1"
  namespace           = "AWS/RDS"
  metric_name         = "AuroraGlobalDBReplicationLag"
  statistic           = "Average"
  period              = 60
  evaluation_periods  = 1
  threshold           = 1000
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  dimensions          = { DBClusterIdentifier = var.aurora_global_cluster_id }
  alarm_actions       = [var.alerts_sns_arn]
  tags                = merge(var.tags, { Tier = "0", Severity = "P1" })
}

# DynamoDB Global Tables replication latency.
resource "aws_cloudwatch_metric_alarm" "dynamodb_replication_lag" {
  for_each = toset(var.dynamodb_global_table_names)

  alarm_name          = "tier0-${var.app_name}-ddb-${each.value}-lag"
  alarm_description   = "DynamoDB Global Tables replication latency > 5s for 5 min"
  namespace           = "AWS/DynamoDB"
  metric_name         = "ReplicationLatency"
  statistic           = "Average"
  period              = 60
  evaluation_periods  = 5
  threshold           = 5000
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  dimensions = {
    TableName       = each.value
    ReceivingRegion = var.secondary_region
  }
  alarm_actions = [var.alerts_sns_arn]
  tags          = merge(var.tags, { Tier = "0" })
}
