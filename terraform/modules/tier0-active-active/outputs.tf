output "global_accelerator_dns_name"  { value = aws_globalaccelerator_accelerator.this.dns_name }
output "global_accelerator_arn"       { value = aws_globalaccelerator_accelerator.this.id }
output "global_accelerator_static_ips" {
  value = aws_globalaccelerator_accelerator.this.ip_sets[0].ip_addresses
}

output "arc_cluster_arn"             { value = aws_route53recoverycontrolconfig_cluster.this.arn }
output "arc_primary_routing_control"   { value = aws_route53recoverycontrolconfig_routing_control.primary.arn }
output "arc_secondary_routing_control" { value = aws_route53recoverycontrolconfig_routing_control.secondary.arn }

output "primary_health_check_id"   { value = aws_route53_health_check.primary.id }
output "secondary_health_check_id" { value = aws_route53_health_check.secondary.id }
