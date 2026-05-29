output "primary_vault_arn"     { value = aws_backup_vault.primary.arn }
output "primary_vault_name"    { value = aws_backup_vault.primary.name }
output "backup_plan_id"        { value = aws_backup_plan.tier2.id }
output "backup_kms_key_arn"    { value = aws_kms_key.backup.arn }
output "cf_template_ssm_param" { value = aws_ssm_parameter.cf_template_url.name }
