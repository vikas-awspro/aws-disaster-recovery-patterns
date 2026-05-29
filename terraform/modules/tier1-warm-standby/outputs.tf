output "global_cluster_id" {
  value = var.create_aurora_global ? aws_rds_global_cluster.this[0].id : null
}
output "primary_health_check_id" { value = aws_route53_health_check.primary.id }
output "primary_record_name"     { value = aws_route53_record.primary.name }
output "failover_alarm_arn"      { value = aws_cloudwatch_metric_alarm.health_check_failover.arn }
