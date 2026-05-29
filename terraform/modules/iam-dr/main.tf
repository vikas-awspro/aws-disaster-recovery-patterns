################################################################################
# Cross-tier IAM:
#   - DR Incident Commander role (assumed during an active disaster)
#   - Failover Lambda execution role (ARC shift, Aurora promote, DRS launch)
#   - SSM Automation service role
#
# Scoped tightly so a compromised failover Lambda can't escalate beyond its
# DR purpose.
################################################################################

data "aws_caller_identity" "current" {}

############################
# DR Incident Commander — assumed by humans during a declared incident
############################

data "aws_iam_policy_document" "ic_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = var.ic_trusted_principals
    }
    condition {
      test     = "Bool"
      variable = "aws:MultiFactorAuthPresent"
      values   = ["true"]
    }
  }
}

resource "aws_iam_role" "incident_commander" {
  name               = "dr-incident-commander"
  assume_role_policy = data.aws_iam_policy_document.ic_assume.json
  max_session_duration = 14400   # 4 hours — Tier 2 RTO upper bound
  tags               = merge(var.tags, { Role = "ic" })
}

resource "aws_iam_role_policy_attachment" "ic" {
  for_each = toset([
    "arn:aws:iam::aws:policy/AmazonRoute53RecoveryReadinessFullAccess",
    "arn:aws:iam::aws:policy/AmazonRoute53RecoveryControlConfigFullAccess",
    "arn:aws:iam::aws:policy/AmazonRoute53RecoveryClusterFullAccess",
    "arn:aws:iam::aws:policy/AmazonRoute53FullAccess",
    "arn:aws:iam::aws:policy/AWSElasticDisasterRecoveryFullAccessPolicy_v2",
    "arn:aws:iam::aws:policy/AWSBackupFullAccess",
    "arn:aws:iam::aws:policy/AmazonSSMAutomationApproverAccess",
    "arn:aws:iam::aws:policy/AmazonRDSFullAccess",
  ])
  role       = aws_iam_role.incident_commander.name
  policy_arn = each.value
}

############################
# Failover Lambda execution role (Tier 0 ARC shift, Tier 1 Aurora promote)
############################

data "aws_iam_policy_document" "lambda_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "failover_lambda" {
  name               = "dr-failover-lambda"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume.json
  tags               = var.tags
}

data "aws_iam_policy_document" "failover_lambda" {
  # Tier 0 — ARC routing-control state updates
  statement {
    sid    = "ARCRoutingControl"
    effect = "Allow"
    actions = [
      "route53-recovery-cluster:GetRoutingControlState",
      "route53-recovery-cluster:UpdateRoutingControlState",
      "route53-recovery-cluster:UpdateRoutingControlStates",
      "route53-recovery-cluster:ListRoutingControls",
    ]
    resources = ["*"]
  }

  # Tier 1 — Aurora Global DB writer promotion
  statement {
    sid    = "AuroraGlobalFailover"
    effect = "Allow"
    actions = [
      "rds:FailoverGlobalCluster",
      "rds:DescribeGlobalClusters",
      "rds:DescribeDBClusters",
    ]
    resources = ["*"]
  }

  # Tier 1 — DRS recovery launch
  statement {
    sid    = "DRSLaunchRecovery"
    effect = "Allow"
    actions = [
      "drs:StartRecovery",
      "drs:DescribeSourceServers",
      "drs:DescribeRecoveryInstances",
      "drs:DescribeJobs",
    ]
    resources = ["*"]
  }

  # Tier 0 + Tier 1 — ECS service scale
  statement {
    sid    = "ECSScale"
    effect = "Allow"
    actions = [
      "ecs:UpdateService",
      "ecs:DescribeServices",
    ]
    resources = ["*"]
  }

  # SSM Parameter Store updates (writer endpoint, DRS source IDs, app config)
  statement {
    sid    = "SSMParameters"
    effect = "Allow"
    actions = [
      "ssm:GetParameter", "ssm:GetParameters",
      "ssm:PutParameter",
      "ssm:StartAutomationExecution",
      "ssm:GetAutomationExecution",
    ]
    resources = [
      "arn:aws:ssm:*:${data.aws_caller_identity.current.account_id}:parameter/dr/*",
      "arn:aws:ssm:*:${data.aws_caller_identity.current.account_id}:automation-definition/DR-*",
      "arn:aws:ssm:*:${data.aws_caller_identity.current.account_id}:automation-execution/*",
    ]
  }

  # Route 53 — DR record updates (Tier 2 weight flip)
  statement {
    sid    = "Route53ChangeRRSet"
    effect = "Allow"
    actions = [
      "route53:ChangeResourceRecordSets",
      "route53:ListResourceRecordSets",
      "route53:GetHostedZone",
    ]
    resources = ["*"]
  }

  # CloudWatch — drill metrics
  statement {
    sid    = "DRMetrics"
    effect = "Allow"
    actions = ["cloudwatch:PutMetricData"]
    resources = ["*"]
    condition {
      test     = "StringEquals"
      variable = "cloudwatch:namespace"
      values   = ["DR"]
    }
  }

  statement {
    sid    = "Logs"
    effect = "Allow"
    actions = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["*"]
  }

  # SNS — alert SOC during a real or drill failover
  statement {
    sid       = "AlertSOC"
    effect    = "Allow"
    actions   = ["sns:Publish"]
    resources = [var.alerts_sns_arn]
  }
}

resource "aws_iam_role_policy" "failover_lambda" {
  name   = "dr-failover-lambda-policy"
  role   = aws_iam_role.failover_lambda.id
  policy = data.aws_iam_policy_document.failover_lambda.json
}

############################
# SSM Automation service role
############################

data "aws_iam_policy_document" "ssm_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ssm.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "ssm_automation" {
  name               = "dr-ssm-automation"
  assume_role_policy = data.aws_iam_policy_document.ssm_assume.json
  tags               = var.tags
}

resource "aws_iam_role_policy" "ssm_automation" {
  name   = "dr-ssm-automation-policy"
  role   = aws_iam_role.ssm_automation.id
  policy = data.aws_iam_policy_document.failover_lambda.json   # same scope as failover Lambda
}

resource "aws_iam_role_policy_attachment" "ssm_automation_managed" {
  role       = aws_iam_role.ssm_automation.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonSSMAutomationRole"
}
