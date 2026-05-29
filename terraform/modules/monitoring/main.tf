################################################################################
# Cross-tier DR Health Dashboard + SNS alerts. (AIG §5.1)
################################################################################

resource "aws_kms_key" "alerts" {
  description             = "DR alerts SNS encryption"
  deletion_window_in_days = 30
  enable_key_rotation     = true
  tags                    = var.tags
}

resource "aws_sns_topic" "alerts" {
  name              = "dr-alerts"
  kms_master_key_id = aws_kms_key.alerts.arn
  tags              = var.tags
}

resource "aws_sns_topic_subscription" "pagerduty" {
  count                  = var.pagerduty_endpoint == "" ? 0 : 1
  topic_arn              = aws_sns_topic.alerts.arn
  protocol               = "https"
  endpoint               = var.pagerduty_endpoint
  endpoint_auto_confirms = true
}

resource "aws_sns_topic_subscription" "email" {
  for_each  = toset(var.email_subscribers)
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = each.value
}

############################
# Dashboard
############################

resource "aws_cloudwatch_dashboard" "dr_health" {
  dashboard_name = "DR-Health-Monitor"
  dashboard_body = templatefile("${path.module}/dashboard.json.tpl", {
    primary_region   = var.primary_region
    secondary_region = var.secondary_region
  })
}
