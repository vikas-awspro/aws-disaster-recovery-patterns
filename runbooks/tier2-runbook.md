# Tier 2 — Pilot Light runbook

Target: **RTO ≤ 4 hours, RPO ≤ 1 hour.**

## Pre-flight (verify before activating)

| Check | Expected | Where |
|-------|----------|-------|
| AWS Backup — last backup job for app | `COMPLETED` < 24 h ago | Backup console → Jobs |
| Cross-region backup copy | `COMPLETED` in DR-region vault | Backup console (DR region) |
| Most recent recovery point | < 1 h age (RPO target) | `aws backup list-recovery-points-by-backup-vault` |
| DRS source server replication | `READY` | DRS console |
| CloudFormation template | Reachable in S3 | `aws s3 ls <template-url>` |
| Pre-deployed DR VPC | Exists | `terraform output -raw vpc_id` (secondary stack) |

## Activation — the 8-step SSM Automation

Started **manually** by the on-call DR engineer (Tier 2 is rarely
unattended). Target total duration 2.5–3.5 h (drill: 2 h 48 min).

```bash
aws ssm start-automation-execution \
    --document-name DR-Tier2-Activate \
    --region ap-southeast-1 \
    --parameters '{
        "AutomationAssumeRole":["arn:aws:iam::ACCT:role/dr-ssm-automation"],
        "AppName":["risk-analytics"],
        "CfTemplateUrl":["https://s3.../tier2-app-stack.yaml"],
        "DrRegion":["ap-southeast-1"],
        "DrVaultName":["tier2-risk-analytics-dr"],
        "DrsSourceServerIds":["s-aaa","s-bbb","s-ccc"],
        "HostedZoneId":["Zxxxxxxxxxx"],
        "AppDnsName":["risk-analytics.example.com"],
        "AlertsSnsArn":["arn:aws:sns:..."]
    }'
```

## Steps (what the Automation does)

| # | Step | Expected duration | Verify with |
|---|------|-------------------|-------------|
| 1 | Record start time | < 1 s | metric `start` |
| 2 | Deploy CloudFormation app stack | ~22 min | `aws cloudformation describe-stacks` |
| 3 | Launch DRS recovery instances | ~18 min | `aws drs describe-recovery-instances` |
| 4 | Find latest backup in DR vault | < 1 min | `aws backup list-recovery-points-by-backup-vault` |
| 5 | Start RDS restore from backup | starts immediately | `aws backup describe-restore-job` |
| 6 | Wait for RDS restore | ~44 min (SQL Server) | `aws rds describe-db-instances` |
| 7 | Update SSM with new RDS endpoint | < 1 s | `/<app>/prod/db-endpoint` updated |
| 8 | Smoke-test app + DB | ~5 min | metric `ActivationDuration` published |
| 9 | Update Route 53 weighted record | < 1 min | `dig <app>.example.com` |
| 10 | Notify | — | SNS message in #dr-war-room |

## If a step fails

The Automation does **not** auto-rollback — Tier 2 activation is
incremental and a partial failure is recoverable. Common failure modes:

| Step | Likely cause | Fix |
|------|--------------|-----|
| CFN stack creation fails | IAM permissions / subnet capacity | Read the stack events, fix the underlying issue, re-run the Automation from the failed step |
| RDS restore fails | KMS key permission for backup vault | Verify the DR-side restore role has `kms:Decrypt` on the cross-region backup CMK |
| App smoke test fails | New DB endpoint not picked up by app | EC2 user data should re-read `/<app>/prod/db-endpoint` from SSM on boot — verify and re-roll the ASG |

## Verify after activation

| Check | Expected |
|-------|----------|
| `GET https://<app>.example.com/health` | 200 from DR ALB |
| RDS — new instance reachable | `SELECT 1` from EC2 |
| Total elapsed | < 4 hours |
| Last backup age at activation | < 1 h (RPO target) |
| Route 53 weighted record | DR weight 100 |

## Failback after primary region recovery

1. Confirm primary region is fully healthy (24-hour soak).
2. Re-establish replication for any data written to DR while it was active —
   this is workload-specific; for SQL Server, usually a one-time backup +
   restore back to primary during a short read-only window on DR.
3. Update Route 53 weight — flip back to primary.
4. Tear down the CloudFormation stack in DR: `aws cloudformation delete-stack`.
5. Restore Tier 2 to pilot-light state (DRS keeps replicating from primary).

## Drill cadence

- **Quarterly** — full activation drill: `python3 scripts/run_drill.py --tier 2 --app risk-analytics`
- After every change to the CloudFormation template or backup plan.

## Cost

Tier 2 pilot light costs ~$300/month for the always-on components (Backup
vault + S3 CRR + DRS replication servers + pre-deployed VPC). Activation
itself starts the meter on EC2 + RDS in DR — budget ~$1,500/month if the
DR region remains active for a full month.
