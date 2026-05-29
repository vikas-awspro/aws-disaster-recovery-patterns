"""
Tier 0 — automated ARC traffic shift Lambda.

Invoked by the CloudWatch alarm tier0-<app>-primary-unhealthy (or its
secondary counterpart). Identifies which region became unhealthy from the
alarm dimensions, then calls UpdateRoutingControlStates to send 100% of
traffic to the healthy region.

ARC's safety rules ensure this cannot route 0% to both regions — the
assertion rule MinPercentageOfHealthyCells = 1 (set in the tier0 module)
blocks an unsafe state. Lambda returns success either way; the SSM
Automation document records the elapsed time.
"""
from __future__ import annotations

import json
import os
import time

import boto3

CLUSTER_ARN_PARAM = "/dr/tier0/arc-cluster-arn"
PRIMARY_RC_PARAM   = "/dr/tier0/{app}/primary-routing-control-arn"
SECONDARY_RC_PARAM = "/dr/tier0/{app}/secondary-routing-control-arn"
ALERTS_TOPIC_ARN   = os.environ["ALERTS_TOPIC_ARN"]


def handler(event, context):
    # CloudWatch alarm event shape — extract alarm + dimensions.
    if "alarmData" in event:
        alarm = event["alarmData"]
        alarm_name = alarm["alarmName"]
        triggering_value = alarm["state"].get("value", "ALARM")
    else:
        alarm_name = event.get("alarm_name", "unknown")
        triggering_value = "ALARM"

    # Convention: tier0-<app>-<region>-unhealthy
    parts = alarm_name.split("-")
    app = parts[1]
    failing = parts[2]    # "primary" or "secondary"

    ssm = boto3.client("ssm")
    cluster_arn = ssm.get_parameter(Name=CLUSTER_ARN_PARAM)["Parameter"]["Value"]
    primary_rc  = ssm.get_parameter(Name=PRIMARY_RC_PARAM.format(app=app))["Parameter"]["Value"]
    secondary_rc = ssm.get_parameter(Name=SECONDARY_RC_PARAM.format(app=app))["Parameter"]["Value"]

    # Set the failing region OFF, the healthy one ON.
    if failing == "primary":
        target_off, target_on = primary_rc, secondary_rc
    else:
        target_off, target_on = secondary_rc, primary_rc

    # ARC uses a regional cluster endpoint — boto picks one of the 5 cells.
    arc = boto3.client("route53-recovery-cluster")
    start = time.time()
    arc.update_routing_control_states(
        UpdateRoutingControlStateEntries=[
            {"RoutingControlArn": target_off, "RoutingControlState": "Off"},
            {"RoutingControlArn": target_on,  "RoutingControlState": "On"},
        ],
    )
    elapsed = time.time() - start

    boto3.client("cloudwatch").put_metric_data(
        Namespace="DR",
        MetricData=[{
            "MetricName": "FailoverDuration",
            "Value": elapsed,
            "Unit": "Seconds",
            "Dimensions": [{"Name": "Tier", "Value": "0"}, {"Name": "App", "Value": app}],
        }],
    )

    boto3.client("sns").publish(
        TopicArn=ALERTS_TOPIC_ARN,
        Subject=f"[DR Tier 0] Traffic shifted away from {failing} — {app}",
        Message=json.dumps({
            "app": app, "failing_region": failing,
            "elapsed_seconds": round(elapsed, 2),
        }, indent=2),
    )

    return {"app": app, "failing_region": failing, "elapsed_seconds": elapsed}
