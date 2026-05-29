################################################################################
# Secondary region (ap-southeast-1) — mirror state stack.
#
# The secondary-region resources (DR VPC, Tier 2 backup vault) are created
# by the primary stack via the alias provider so that one apply produces a
# coherent multi-region posture. This stack exists to host the same SSM
# Automation documents in the DR region (the IC may be issuing the runbook
# from the secondary console when the primary is down).
################################################################################

resource "aws_ssm_document" "tier0_traffic_shift" {
  name            = "DR-Tier0-TrafficShift"
  document_type   = "Automation"
  document_format = "YAML"
  content         = file("${path.module}/../../../ssm-documents/tier0-traffic-shift.yml")
  tags = {
    Project = "aws-disaster-recovery-patterns"
    Role    = "secondary-runbook"
  }
}

resource "aws_ssm_document" "tier1_failover" {
  name            = "DR-Tier1-Failover"
  document_type   = "Automation"
  document_format = "YAML"
  content         = file("${path.module}/../../../ssm-documents/tier1-failover.yml")
  tags = {
    Project = "aws-disaster-recovery-patterns"
    Role    = "secondary-runbook"
  }
}

resource "aws_ssm_document" "tier2_activate" {
  name            = "DR-Tier2-Activate"
  document_type   = "Automation"
  document_format = "YAML"
  content         = file("${path.module}/../../../ssm-documents/tier2-activate.yml")
  tags = {
    Project = "aws-disaster-recovery-patterns"
    Role    = "secondary-runbook"
  }
}

output "ic_role_arn"       { value = data.terraform_remote_state.primary.outputs.ic_role_arn }
output "alerts_sns_arn"    { value = data.terraform_remote_state.primary.outputs.alerts_sns_arn }
output "dashboard_name"    { value = data.terraform_remote_state.primary.outputs.dr_dashboard_name }
