output "alerts_sns_arn"  { value = aws_sns_topic.alerts.arn }
output "kms_key_arn"     { value = aws_kms_key.alerts.arn }
output "dashboard_name"  { value = aws_cloudwatch_dashboard.dr_health.dashboard_name }
