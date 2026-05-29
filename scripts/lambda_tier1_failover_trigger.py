"""
Tier 1 — invokes the DR-Tier1-Failover SSM Automation when the Route 53
health-check alarm fires. Passes the app's configuration (global cluster ID,
ECS service list, etc.) from SSM Parameter Store into the Automation
document so the same document handles any Tier 1 workload.
"""
from __future__ import annotations

import json
import os

import boto3

AUTOMATION_DOC      = os.environ["AUTOMATION_DOC"]
AUTOMATION_ROLE_ARN = os.environ["AUTOMATION_ROLE_ARN"]
ALERTS_TOPIC_ARN    = os.environ["ALERTS_TOPIC_ARN"]


def _ssm_param(name: str) -> str:
    return boto3.client("ssm").get_parameter(Name=name)["Parameter"]["Value"]


def _ssm_param_list(name: str) -> list[str]:
    return [x for x in _ssm_param(name).split(",") if x]


def handler(event, context):
    alarm_name = event.get("alarmData", {}).get("alarmName", event.get("alarm_name", ""))
    parts = alarm_name.split("-")
    if len(parts) < 2 or parts[0] != "tier1":
        raise ValueError(f"Unexpected alarm name shape: {alarm_name}")
    app = parts[1]

    params = {
        "AutomationAssumeRole":   [AUTOMATION_ROLE_ARN],
        "AppName":                [app],
        "GlobalClusterId":        [_ssm_param(f"/dr/tier1/{app}/global-cluster-id")],
        "DrClusterArn":           [_ssm_param(f"/dr/tier1/{app}/dr-cluster-arn")],
        "DrRegion":               [_ssm_param(f"/dr/tier1/{app}/dr-region")],
        "EcsCluster":             [_ssm_param(f"/dr/tier1/{app}/ecs-cluster")],
        "EcsServices":            _ssm_param_list(f"/dr/tier1/{app}/ecs-services"),
        "DesiredCountFull":       [_ssm_param(f"/dr/tier1/{app}/desired-count-full")],
        "DrsSourceServerIds":     _ssm_param_list(f"/dr/tier1/{app}/source-server-ids"),
        "AlertsSnsArn":           [ALERTS_TOPIC_ARN],
    }

    resp = boto3.client("ssm").start_automation_execution(
        DocumentName=AUTOMATION_DOC,
        Parameters=params,
        Tags=[{"Key": "App", "Value": app}, {"Key": "Tier", "Value": "1"}],
    )

    boto3.client("sns").publish(
        TopicArn=ALERTS_TOPIC_ARN,
        Subject=f"[DR Tier 1] FAILOVER STARTED — {app}",
        Message=json.dumps({
            "app": app,
            "automation_execution_id": resp["AutomationExecutionId"],
            "target_rto_minutes": 15,
        }, indent=2),
    )

    return {"automation_execution_id": resp["AutomationExecutionId"]}
