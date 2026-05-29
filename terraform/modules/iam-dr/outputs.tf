output "incident_commander_role_arn" { value = aws_iam_role.incident_commander.arn }
output "failover_lambda_role_arn"    { value = aws_iam_role.failover_lambda.arn }
output "ssm_automation_role_arn"     { value = aws_iam_role.ssm_automation.arn }
