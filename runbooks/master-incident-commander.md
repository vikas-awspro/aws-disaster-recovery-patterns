# Master DR runbook — Incident Commander

**Break-glass document. Read Section 1 before doing anything.**

This runbook is the entry point for any declared DR event. It tells the
on-call Incident Commander (IC) which sub-runbook to execute and in what
order. The IC's job is **coordination, not execution** — DBAs / Cloud /
App teams own their tier's runbook, the IC sequences them.

## 1. First five minutes

| # | Action | Owner | Source |
|---|--------|-------|--------|
| 1 | Open #dr-war-room Slack channel + bridge call | IC | This page |
| 2 | Assume the `dr-incident-commander` IAM role with MFA | IC | terraform output `ic_role_arn` |
| 3 | Open the `DR-Health-Monitor` CloudWatch dashboard | IC | terraform output `dr_dashboard_name` |
| 4 | Identify affected workloads — query AWS Health + Route 53 health checks | IC | dashboard widgets 1, 5 |
| 5 | Classify event scope: regional / AZ / single workload / service-control-plane | IC | matrix in §2 |

## 2. Incident scope → runbook selection

| Symptom | Scope | Runbook |
|---------|-------|---------|
| Global Accelerator health drops to 0 in one region | Single region down | [tier0-runbook.md](tier0-runbook.md) — usually automatic, IC verifies |
| Route 53 health check fails for a Tier 1 app | Single Tier 1 app | [tier1-runbook.md](tier1-runbook.md) — SSM Automation should auto-fire |
| Aurora primary endpoint unreachable, replica lag growing | Database-only | [tier1-runbook.md](tier1-runbook.md) §3 — promote replica |
| Primary region fully unavailable > 30 min | Regional disaster | All tiers — see §3 below for ordering |
| Single workload returns 5xx for > 5 min, region healthy | Workload-specific | App-team incident, **not** a DR event — do not declare |
| Service-control-plane disruption (e.g. EC2 launches failing region-wide) | Regional disaster | All tiers — see §3 below |

## 3. Regional disaster — execution order

When the entire primary region is degraded for **> 30 minutes** the IC
runs all three tier runbooks in this order. The order matters: Tier 0 is
automatic and is usually already done; Tier 1 fires next so customer-facing
apps recover; Tier 2 activates last because it has the longest RTO and
no customers are blocked on it.

```
T+0:00   Declare disaster. Open war room.

T+0:00   Tier 0 — verify ARC shift completed automatically.
         If not, execute tier0-runbook.md §4 manually. (Target: 30s)

T+0:05   Tier 1 — confirm DR-Tier1-Failover SSM Automation fired for each app.
         If stuck > 10 min, switch to tier1-runbook.md §5 manual execution.
         (Target: 15 min per app, run in parallel for multiple apps)

T+0:30   Tier 2 — IC starts DR-Tier2-Activate runbooks for Tier 2 apps.
         Execute in priority order (most-business-impacting first).
         (Target: 4 h per app, but they run in parallel)

T+4:00   All tiers should be healthy in DR region.
         IC declares "all services restored", switches to monitor mode.

T+24:00  Schedule failback workshop with engineering leads.
```

## 4. Communication cadence

| When | Audience | Channel | Content |
|------|----------|---------|---------|
| T+0:00 | All DR team | #dr-war-room | "Declared. Affected scope: X." |
| T+0:00 | Exec sponsor | SMS + email | "DR event declared. Following IC runbook." |
| T+0:15 | Exec sponsor | Email | First status update: tier 0 status, tier 1 ETA |
| Every 30 min | All stakeholders | Email + Slack | Status update with metrics |
| Resolution | Everyone | Email + Slack | "All services restored. Failback plan T+24h." |

## 5. Escalation contacts

Maintained in [contacts.md](contacts.md) — keep that file private; this
repo holds only role names + procedure.

## 6. Post-incident

- [ ] Post-mortem doc within 5 business days (blameless template).
- [ ] Update [drill-results.yaml](../drills/drill-results.yaml) — was this a real failover or drill?
- [ ] If runbook steps were unclear or wrong, raise a PR to fix them.
- [ ] Schedule the next quarterly Game Day to validate the fix.

## 7. Declaration authority + reversibility

A DR declaration is **irreversible in its immediate effects**:

- Once ARC routing controls flip, traffic is on the DR region. To shift back
  you execute the same procedure in reverse.
- Once Aurora Global DB is promoted in the DR region, the primary cluster
  becomes a standalone cluster — failback is a planned re-replication, not
  an undo.
- Once Tier 2 is activated, the DR app stack is running on AWS billing.

**Authority to declare**: the on-call Cloud Architect or a delegate listed
in [contacts.md](contacts.md). Confirm in writing on #dr-war-room before
any tier runbook is started.
