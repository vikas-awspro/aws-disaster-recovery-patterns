# Tier 1 — Warm Standby runbook

Target: **RTO ≤ 15 minutes, RPO ≤ 1 minute.**

## Pre-flight (steady-state checks the IC verifies before declaring)

| Check | Expected | Where |
|-------|----------|-------|
| Aurora Global DB replica lag | < 5 s | CloudWatch `AuroraGlobalDBReplicationLag` |
| DRS source server replication state | `READY` for all sources | DRS console → Source servers |
| DR-region ECS services | 4 tasks each (50% warm) | ECS console (DR region) |
| Route 53 primary health check | Healthy | Route 53 console |

## Automated failover (the default path)

The Route 53 health check alarm fires → `lambda_tier1_failover_trigger`
invokes the `DR-Tier1-Failover` SSM Automation document.

**IC verifies the Automation is progressing:**

```bash
# Find the active execution
aws ssm describe-automation-executions \
    --filters "Key=DocumentName,Values=DR-Tier1-Failover" \
              "Key=ExecutionStatus,Values=InProgress" \
    --max-items 5

# Watch step-level progress
aws ssm get-automation-execution --automation-execution-id <id> \
    --query 'AutomationExecution.StepExecutions[*].[StepName,StepStatus]' \
    --output table
```

## Failover steps (what the SSM Automation does)

| # | Step | Expected | If stuck |
|---|------|----------|----------|
| 1 | Record start time | metric `start` set | n/a |
| 2 | Promote Aurora Global DB writer | DR cluster `available` writer | DBA Lead — `aws rds failover-global-cluster` manually |
| 3 | Wait for DR cluster available | < 60 s typical | DBA — describe cluster status |
| 4 | Update SSM Parameter Store with new DB endpoint | `/<app>/prod/db-endpoint` updated | Cloud Eng — manual `put-parameter` |
| 5 | Launch DRS recovery instances | DRS jobs running | Cloud Eng — `aws drs start-recovery` |
| 6 | Wait 8 min for DRS instances | EC2 instances `running` | If > 15 min: page Cloud Eng lead |
| 7 | Scale ECS services from 4 → 8 | `runningCount = 8` | Cloud Eng — `aws ecs update-service` |
| 8 | Wait for /health = 200 on DR ALB | 200 within 10 min | App team — investigate startup errors |
| 9 | Publish FailoverDuration metric | metric visible in CW | n/a |
| 10 | Notify SNS | message in #dr-war-room | n/a |

## Manual execution (Automation stuck > 10 minutes)

Switch to manual at the stuck step. Continue from the step number above.
Do not start over — the earlier steps are idempotent but re-running them
adds wall-clock time you don't have.

```bash
# Step 2 manually (Aurora promotion)
aws rds failover-global-cluster \
    --global-cluster-identifier core-banking-global \
    --target-db-cluster-identifier arn:aws:rds:ap-southeast-1:ACCT:cluster:core-banking-dr

# Step 4 manually (update DB endpoint)
aws ssm put-parameter --name /core-banking/prod/db-endpoint \
    --value core-banking-dr.cluster-xxx.ap-southeast-1.rds.amazonaws.com \
    --type String --overwrite

# Step 5 manually (DRS launch)
aws drs start-recovery --source-servers \
    "$(aws ssm get-parameter --name /dr/tier1/core-banking/source-server-ids \
       --query 'Parameter.Value' --output text \
       | tr ',' '\n' | awk '{print "{\"sourceServerID\":\""$1"\"}"}' \
       | paste -sd ',' | sed 's/^/[/' | sed 's/$/]/')"

# Step 7 manually (ECS scale)
for svc in core-banking-api core-banking-worker; do
    aws ecs update-service --cluster core-banking-dr \
        --service $svc --desired-count 8
done
```

## Verify success

| Check | Expected |
|-------|----------|
| `dig <app>.example.com` → DR ALB | Route 53 failover record now points to DR |
| `GET https://<app>.example.com/health` | 200 |
| Aurora Global DB — DR cluster | Writer |
| ECS services in DR — desired count | 8 |
| Total elapsed time | < 15 minutes (target RTO) |
| Data loss | 0 transactions (verify with DBA spot-check) |

## Failback to primary

Failback is a **planned** activity once the primary region is healthy.
Target failback duration: ≤ 2 hours (drill measured 1h 22min).

1. Re-establish Aurora Global Database: detach the standalone cluster
   (DR) and add the primary region as a secondary.
2. Wait for replication to catch up (CloudWatch lag < 5s).
3. Aurora `failover-global-cluster` — promote the primary back to writer.
4. Update SSM Parameter Store with primary writer endpoint.
5. Scale DR ECS back from 8 → 4 (warm).
6. Update Route 53 — primary failover record back to PRIMARY priority.

## Drill cadence

- **Quarterly** full failover drill: `python3 scripts/run_drill.py --tier 1 --app core-banking`
- **Monthly** Aurora promotion test (just step 2 — < 1 min).
