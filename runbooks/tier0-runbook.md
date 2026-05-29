# Tier 0 — Multi-Site Active/Active runbook

Target: **RTO 0 minutes, RPO < 1 second.** Both regions are always
production — there is no "failover", there is only a traffic shift.

## Normal operations

| Component | State | Where to check |
|-----------|-------|----------------|
| Global Accelerator | Both endpoint groups at 50% dial, healthy | AGA console → Endpoint groups |
| ARC routing controls | Both regions `On` | ARC console → Routing controls |
| Aurora Global DB | Writer in primary, replica < 1s lag | RDS console + CloudWatch `AuroraGlobalDBReplicationLag` |
| DynamoDB Global Tables | Both replicas active | DynamoDB console → Global Tables |
| ElastiCache Global Datastore | Replication healthy | ElastiCache console → Global Datastore |

## Automatic traffic shift (the 99% case)

Triggered by `tier0-<app>-primary-unhealthy` or `tier0-<app>-secondary-unhealthy`
CloudWatch alarm. The [`lambda_arc_shift`](../scripts/lambda_arc_shift.py)
function:

1. Reads ARC cluster ARN + routing-control ARNs from SSM Parameter Store
2. Calls `UpdateRoutingControlStates` — failing region OFF, healthy ON
3. ARC safety rule (`MinPercentageOfHealthyCells = 1`) blocks unsafe state
4. Publishes `FailoverDuration` metric
5. Notifies SNS

**The IC verifies it ran**:

```bash
# Check the routing control state
aws route53-recovery-cluster get-routing-control-state \
    --routing-control-arn $(aws ssm get-parameter --name /dr/tier0/payments/secondary-routing-control-arn --query Parameter.Value --output text)

# Check the FailoverDuration metric
aws cloudwatch get-metric-statistics --namespace DR \
    --metric-name FailoverDuration \
    --dimensions Name=Tier,Value=0 Name=App,Value=payments \
    --start-time "$(date -u -d '1 hour ago' --iso-8601=seconds)" \
    --end-time   "$(date -u --iso-8601=seconds)" \
    --period 60 --statistics Maximum
```

## Manual traffic shift (the 1% case — automation failed)

If the alarm fired but the Lambda didn't shift, execute manually:

```bash
CLUSTER=$(aws ssm get-parameter --name /dr/tier0/arc-cluster-arn --query Parameter.Value --output text)
PRIMARY_RC=$(aws ssm get-parameter --name /dr/tier0/payments/primary-routing-control-arn --query Parameter.Value --output text)
SECONDARY_RC=$(aws ssm get-parameter --name /dr/tier0/payments/secondary-routing-control-arn --query Parameter.Value --output text)

aws route53-recovery-cluster update-routing-control-states \
    --update-routing-control-state-entries \
    "[{\"RoutingControlArn\":\"$PRIMARY_RC\",\"RoutingControlState\":\"Off\"},
      {\"RoutingControlArn\":\"$SECONDARY_RC\",\"RoutingControlState\":\"On\"}]"
```

ARC safety rules will reject the call if it would leave both controls OFF.

## Verify after shift

| Check | Expected |
|-------|----------|
| `GET https://api.payments.example.com/health` from external client | 200 |
| Active user sessions retained (Redis Global Datastore) | 100% |
| Aurora writer region | Now matches the on-region |
| FailoverDuration metric | < 30 s |
| ARC routing control state — secondary | `On` |
| ARC routing control state — primary | `Off` |

## Shift back

```bash
aws route53-recovery-cluster update-routing-control-states \
    --update-routing-control-state-entries \
    "[{\"RoutingControlArn\":\"$PRIMARY_RC\",\"RoutingControlState\":\"On\"},
      {\"RoutingControlArn\":\"$SECONDARY_RC\",\"RoutingControlState\":\"On\"}]"
```

Both regions back to 50/50.

## Drill cadence

- **Monthly** — zonal shift drill (shift one AZ at a time, then back).
- **Quarterly** — full regional traffic shift drill (this runbook).
- After every major architecture change to Tier 0 services.

Run via `python3 scripts/run_drill.py --tier 0 --app payments`.
