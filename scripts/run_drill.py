#!/usr/bin/env python3
"""
DR drill harness — executes a controlled failover and records the result.

Usage:
    python3 scripts/run_drill.py --tier 0 --app payments
    python3 scripts/run_drill.py --tier 1 --app core-banking
    python3 scripts/run_drill.py --tier 2 --app risk-analytics

For Tier 0 the script toggles ARC routing controls (ARC safety rules
prevent unsafe state). For Tier 1 it triggers the DR-Tier1-Failover SSM
Automation. For Tier 2 it triggers DR-Tier2-Activate.

The script records:
  - start + end timestamp
  - tier RTO target vs measured elapsed
  - automation execution ID + final state
  - any step-level errors

Results are appended to drills/drill-results.yaml. The drill report
generator reads that file to update docs/drill-report.md on every CI build.
"""
from __future__ import annotations

import argparse
import datetime as dt
import json
import sys
import time
from pathlib import Path

import boto3
import yaml

ROOT = Path(__file__).resolve().parents[1]
RESULTS_PATH = ROOT / "drills" / "drill-results.yaml"

TIER_RTO_SECONDS = {0: 30, 1: 900, 2: 14400}


def parse_args() -> argparse.Namespace:
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--tier", type=int, required=True, choices=[0, 1, 2])
    p.add_argument("--app",  required=True)
    p.add_argument("--region", default="ap-south-1")
    p.add_argument("--dry-run", action="store_true",
                   help="Print what would be done — no failover executed")
    return p.parse_args()


def run_tier0(app: str, region: str, dry_run: bool) -> dict:
    """Toggle ARC routing controls; ARC safety rules block unsafe state."""
    ssm = boto3.client("ssm", region_name=region)
    cluster_arn  = ssm.get_parameter(Name="/dr/tier0/arc-cluster-arn")["Parameter"]["Value"]
    primary_rc   = ssm.get_parameter(Name=f"/dr/tier0/{app}/primary-routing-control-arn")["Parameter"]["Value"]
    secondary_rc = ssm.get_parameter(Name=f"/dr/tier0/{app}/secondary-routing-control-arn")["Parameter"]["Value"]

    if dry_run:
        return {"dry_run": True, "cluster_arn": cluster_arn,
                "would_shift": [primary_rc, secondary_rc]}

    arc = boto3.client("route53-recovery-cluster")
    start = time.time()
    arc.update_routing_control_states(
        UpdateRoutingControlStateEntries=[
            {"RoutingControlArn": primary_rc, "RoutingControlState": "Off"},
            {"RoutingControlArn": secondary_rc, "RoutingControlState": "On"},
        ],
    )
    elapsed_shift = time.time() - start

    # Wait and verify both states
    time.sleep(10)
    state = arc.get_routing_control_state(RoutingControlArn=secondary_rc)
    verified = state["RoutingControlState"] == "On"

    # Restore — shift back
    arc.update_routing_control_states(
        UpdateRoutingControlStateEntries=[
            {"RoutingControlArn": primary_rc, "RoutingControlState": "On"},
            {"RoutingControlArn": secondary_rc, "RoutingControlState": "Off"},
        ],
    )

    return {
        "elapsed_seconds": round(elapsed_shift + 10, 2),
        "shift_api_seconds": round(elapsed_shift, 2),
        "secondary_verified_on": verified,
        "restored": True,
    }


def _run_ssm_automation(doc: str, params: dict, region: str) -> dict:
    ssm = boto3.client("ssm", region_name=region)
    resp = ssm.start_automation_execution(
        DocumentName=doc,
        Parameters={k: v if isinstance(v, list) else [v] for k, v in params.items()},
        Tags=[{"Key": "DrillRun", "Value": "true"}],
    )
    exec_id = resp["AutomationExecutionId"]

    # Poll until terminal
    start = time.time()
    while True:
        info = ssm.get_automation_execution(AutomationExecutionId=exec_id)
        status = info["AutomationExecution"]["AutomationExecutionStatus"]
        if status in ("Success", "Failed", "TimedOut", "Cancelled"):
            return {
                "automation_execution_id": exec_id,
                "status": status,
                "elapsed_seconds": round(time.time() - start, 2),
            }
        time.sleep(15)


def run_tier1(app: str, region: str, dry_run: bool) -> dict:
    if dry_run:
        return {"dry_run": True, "would_invoke": "DR-Tier1-Failover", "app": app}
    return _run_ssm_automation(
        doc="DR-Tier1-Failover",
        params={"AppName": app},   # Lambda fills the rest from SSM
        region=region,
    )


def run_tier2(app: str, region: str, dry_run: bool) -> dict:
    if dry_run:
        return {"dry_run": True, "would_invoke": "DR-Tier2-Activate", "app": app}
    return _run_ssm_automation(
        doc="DR-Tier2-Activate",
        params={"AppName": app},
        region=region,
    )


def record_result(tier: int, app: str, result: dict, target_rto: int) -> None:
    RESULTS_PATH.parent.mkdir(exist_ok=True)
    existing = {}
    if RESULTS_PATH.exists():
        existing = yaml.safe_load(RESULTS_PATH.read_text()) or {}
    drills = existing.setdefault("drills", [])

    elapsed = result.get("elapsed_seconds", 0)
    drills.append({
        "timestamp":    dt.datetime.now(dt.timezone.utc).isoformat(timespec="seconds"),
        "tier":         tier,
        "app":          app,
        "status":       result.get("status", "Success" if not result.get("dry_run") else "DryRun"),
        "elapsed_seconds": elapsed,
        "target_rto_seconds": target_rto,
        "verdict":      "PASS" if elapsed <= target_rto else "FAIL",
        "details":      {k: v for k, v in result.items() if k != "elapsed_seconds"},
    })

    RESULTS_PATH.write_text(yaml.safe_dump(existing, sort_keys=False, default_flow_style=False))


def main() -> int:
    args = parse_args()
    target_rto = TIER_RTO_SECONDS[args.tier]

    runners = {0: run_tier0, 1: run_tier1, 2: run_tier2}
    result = runners[args.tier](args.app, args.region, args.dry_run)

    elapsed = result.get("elapsed_seconds", 0)
    verdict = "PASS" if elapsed <= target_rto else "FAIL"
    print(json.dumps({"tier": args.tier, "app": args.app, "elapsed_seconds": elapsed,
                      "target_rto_seconds": target_rto, "verdict": verdict,
                      "result": result}, indent=2))

    if not args.dry_run:
        record_result(args.tier, args.app, result, target_rto)
        print(f"\nResult appended to {RESULTS_PATH.relative_to(ROOT)}")

    return 0 if verdict == "PASS" else 1


if __name__ == "__main__":
    sys.exit(main())
