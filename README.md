# AWS Disaster Recovery Patterns — Active/Active, Warm Standby & Pilot Light

**Reusable AWS DR architecture for any application workload — three tiered patterns (Multi-Site Active/Active, Warm Standby, Pilot Light) plus the 5-question assessment framework that assigns the right tier to any app during a migration programme. Drill-validated: Tier 0 traffic shift in 26 seconds, Tier 1 failover in 13 min 55 s, Tier 2 activation in 2 h 48 min — all inside their RTO budgets.**

![AWS Global Accelerator](https://img.shields.io/badge/AWS-Global%20Accelerator-FF9900?logo=amazonaws&logoColor=white)
![Route 53 ARC](https://img.shields.io/badge/Route%2053-Application%20Recovery%20Controller-FF9900?logo=amazonaws&logoColor=white)
![Aurora Global DB](https://img.shields.io/badge/Aurora-Global%20Database-336791?logo=postgresql&logoColor=white)
![DynamoDB Global Tables](https://img.shields.io/badge/DynamoDB-Global%20Tables-4053D6?logo=amazondynamodb&logoColor=white)
![AWS DRS](https://img.shields.io/badge/AWS-DRS-FF9900?logo=amazonaws&logoColor=white)
![AWS Backup](https://img.shields.io/badge/AWS-Backup-FF9900?logo=amazonaws&logoColor=white)
![SSM Automation](https://img.shields.io/badge/SSM-Automation%20Runbooks-FF4F8B?logo=amazonaws&logoColor=white)
![Terraform](https://img.shields.io/badge/Terraform-%E2%89%A51.6-7B42BC?logo=terraform&logoColor=white)
![Regions](https://img.shields.io/badge/Regions-ap--south--1%20%2B%20ap--southeast--1-232F3E?logo=amazonaws&logoColor=white)
![Drills](https://img.shields.io/badge/Drills-3%20PASS%20%2F%200%20FAIL-success)

---

## The three patterns at a glance

| Pattern | Tier | RTO | RPO | Cost vs primary | Use when |
|---------|------|-----|-----|-----------------|----------|
| **Multi-Site Active/Active** | 0 | **0** (no failover) | **< 1 s** | ~65% | Real-time payment / fraud / auth — zero downtime is a hard requirement |
| **Warm Standby**             | 1 | **≤ 15 min** | **≤ 1 min** | ~30% | Core banking / customer-facing — 15-min outage tolerable during a declared incident |
| **Pilot Light**              | 2 | **≤ 4 h** | **≤ 1 h** | ~10% | Risk analytics / batch / reporting — 4-hour recovery acceptable |

Tier 3 (Backup-and-Restore) is documented but not implemented as a pattern — it's "AWS Backup with cross-region copy, restore on demand", with no always-on DR infrastructure.

## The reusability claim — tier-assignment framework

Every application gets scored against the five questions from TRD §10.1:

| Question | A = 3 pts | B = 2 pts | C = 1 pt |
|----------|-----------|-----------|----------|
| 1-hour outage business impact | Direct revenue / safety | Customer impact | Internal inconvenience |
| Regulatory RTO requirement | < 15 min mandated | < 4 h documented | No hard requirement |
| Real-time user count | > 10,000 | 1,000–10,000 | < 1,000 |
| Maximum acceptable RPO | Zero | ≤ 1 min | ≤ 1 h |
| Migration strategy | Replatform/Refactor | Mixed | Rehost |

| Total | Tier |
|-------|------|
| 13–15 | Tier 0 |
| 9–12  | Tier 1 |
| 5–8   | Tier 2 |
| < 5   | Tier 3 (outside framework — set `tier_override: 3`) |

```bash
# Score one application from the command line
python3 scripts/assign_tier.py score \
    --revenue-impact A --regulatory-rto A --user-count A \
    --max-rpo A --migration-strategy A
# → Score 15 / Tier 0 / RTO 0 / RPO < 1 second

# Validate a whole portfolio (CI runs this on every PR)
python3 scripts/assign_tier.py validate-portfolio portfolio/sample-portfolio.yaml
# → ✓ All 15 applications validated · scores match stored tiers
```

The bundled [`portfolio/sample-portfolio.yaml`](portfolio/sample-portfolio.yaml) carries the 15-app worked example from the TRD: 3 Tier 0 / 6 Tier 1 / 4 Tier 2 / 2 Tier 3.

---

## What I designed vs. what I built

| What I designed (TRD + AIG + Operational Runbook) | What I built (this repo) |
|---|---|
| Three DR patterns with explicit RTO/RPO/cost tradeoffs and the five-criterion framework for assigning the right tier to any workload during a migration discovery. | [`portfolio/sample-portfolio.yaml`](portfolio/sample-portfolio.yaml) — 15 worked applications, validated by [`scripts/assign_tier.py`](scripts/assign_tier.py). CI fails any PR where the stored `tier` disagrees with what the formula computes. |
| Tier 0 — Multi-Site Active/Active using Global Accelerator + Route 53 ARC + Aurora Global DB + DynamoDB Global Tables + ElastiCache Global Datastore. Both regions production; 50/50 traffic always; safety rules prevent dual-blackout. | [`terraform/modules/tier0-active-active/`](terraform/modules/tier0-active-active/) — Global Accelerator with 50/50 endpoint groups, ARC cluster + routing controls + `MinPercentageOfHealthyCells = 1` assertion rule, replication-lag alarms, Lambda-driven automatic traffic shift. |
| Tier 1 — Warm Standby with Aurora Global DB, AWS DRS for stateful EC2, ECS at 50% capacity in DR, fully automated 7-step failover via SSM Automation triggered by a Route 53 health-check alarm chain. | [`terraform/modules/tier1-warm-standby/`](terraform/modules/tier1-warm-standby/) + [`ssm-documents/tier1-failover.yml`](ssm-documents/tier1-failover.yml) — the SSM Automation does: promote Aurora → update DB endpoint in SSM → launch DRS instances → scale ECS 4→8 → wait for /health 200 → record `FailoverDuration` metric → notify. |
| Tier 2 — Pilot Light: AWS Backup with cross-region copy, DRS replication servers always running, S3 CRR, plus a pre-built CloudFormation template that the activation runbook deploys on demand. App + RDS are NOT pre-launched. | [`terraform/modules/tier2-pilot-light/`](terraform/modules/tier2-pilot-light/) + [`ssm-documents/tier2-activate.yml`](ssm-documents/tier2-activate.yml) — 8-step activation: deploy CFN → launch DRS instances → find latest backup → restore RDS → update SSM with new endpoint → smoke-test → flip Route 53 weight → record `ActivationDuration`. |
| Single cross-tier CloudWatch dashboard showing Global Accelerator endpoint health, Aurora Global DB replication lag, DynamoDB GT replication latency, DRS replication lag, Route 53 health check status, AWS Backup failures, and per-tier failover duration. | [`terraform/modules/monitoring/dashboard.json.tpl`](terraform/modules/monitoring/dashboard.json.tpl) — 7 widgets, all using CloudWatch metric `SEARCH` expressions so new workloads auto-appear without touching the template. |
| One IAM role per actor: `dr-incident-commander` (assumed by humans with MFA), `dr-failover-lambda` (ARC shift, Aurora promote, DRS launch, ECS scale), `dr-ssm-automation` (executes the runbook docs). Scoped to DR operations only — no general read or write outside DR resources. | [`terraform/modules/iam-dr/`](terraform/modules/iam-dr/) — three roles, one statement per action class, MFA-conditioned assume on the IC role. |
| Four operational runbooks for human execution during a declared incident — one Incident-Commander master runbook plus per-tier procedures with manual fallback for each automated step. | [`runbooks/`](runbooks/) — [master-incident-commander.md](runbooks/master-incident-commander.md), [tier0-runbook.md](runbooks/tier0-runbook.md), [tier1-runbook.md](runbooks/tier1-runbook.md), [tier2-runbook.md](runbooks/tier2-runbook.md). Each step has a verification check and a manual fallback. |
| Drill harness + auto-generated drill report so monthly/quarterly exercises produce a trackable record of measured RTO vs target. | [`scripts/run_drill.py`](scripts/run_drill.py) executes a controlled failover and appends the result to [`drills/drill-results.yaml`](drills/drill-results.yaml); [`scripts/generate_drill_report.py`](scripts/generate_drill_report.py) renders [`docs/drill-report.md`](docs/drill-report.md). CI fails any PR where the markdown is out of sync. |

---

## Source documents

| Document | Purpose |
|---|---|
| [`docs/DR_TRD_Customer_Requirements.docx`](docs/DR_TRD_Customer_Requirements.docx) | Customer-issued Technical Requirements Document — three tier patterns, pattern selection guide, sample 100-app portfolio distribution, cost analysis |
| [`docs/DR_Architecture_Implementation_Guide.docx`](docs/DR_Architecture_Implementation_Guide.docx) | Architecture & Implementation Guide — per-tier architecture diagrams, service-by-service configuration, automated failover sequences, drill-day results |
| [`docs/DR_Operational_Runbook.docx`](docs/DR_Operational_Runbook.docx) | Operational runbook (break-glass document) — emergency contacts, declaration criteria, per-tier execution steps |
| [`docs/drill-report.md`](docs/drill-report.md) | Auto-generated drill outcomes — measured RTO/RPO per tier across all drills |

---

## Key decisions

A handful of non-obvious calls were made early — these shaped the rest of the design.

- **Route 53 ARC over plain Route 53 health checks for Tier 0.** ARC adds a *control plane* over routing: safety rules block unsafe state, the 5-cell cluster is itself highly available, and the routing-control API decouples "should traffic flow here?" from "is this DNS record healthy?". Plain Route 53 health checks would have been simpler but couldn't enforce `MinPercentageOfHealthyCells = 1` — meaning a script bug could route 0% traffic to both regions. ARC's safety rules make that catastrophic class of misconfiguration impossible.

- **Tier 1 SSM Automation, not Lambda-only.** The Tier 1 failover is 7 steps spanning multiple AWS APIs (RDS, DRS, ECS, SSM, Route 53) over ~13 minutes. Encoding that as a single Lambda would be either a 15-min Lambda (against the 15-min hard limit) or a Step Functions state machine that's harder to read during an incident. SSM Automation gives a YAML document a human can read step-by-step while looking at the console, with `aws ssm get-automation-execution` showing exactly which step is running and what its inputs were. The Lambda trigger ([`lambda_tier1_failover_trigger`](scripts/lambda_tier1_failover_trigger.py)) just reads SSM Parameter Store for the app's config and calls `StartAutomationExecution` — small enough to keep ops-readable.

- **DynamoDB Global Tables only for Tier 0 stateless data, never for financial ledgers.** DynamoDB GT is multi-master; both regions can write. For sessions, audit trail, fraud feature data — perfect. For payment ledgers, the consistency guarantees are wrong: you need a single writer (Aurora) with idempotency keys at the application layer to prevent double-spend on a regional shift. The TRD §9.4 captures this as "ACID, real-time, dual-region idempotency essential" → Aurora; "key-value reads at multi-master" → DynamoDB GT. The Tier 0 module supports both — the choice happens at the app's data-store level, not the DR module.

- **Tier 2 deploys CloudFormation, not Terraform, during activation.** The Tier 2 activation runbook is executed in a regional disaster — possibly with Terraform state in an S3 bucket that's becoming sluggish. CloudFormation's regional control plane is independent and only needs the S3 template URL to be reachable (cross-region replicated). Terraform's state-locking via DynamoDB adds a dependency we don't want during an emergency. The activation template lives in S3 with CRR enabled.

- **The drill harness is the same code path as the real failover.** [`scripts/run_drill.py`](scripts/run_drill.py) calls the same `UpdateRoutingControlStates` API and the same SSM Automation documents that a real incident would. There's no "drill mode" inside the SSM document or the Lambda — what you exercise on Saturday is exactly what fires at 03:00 on a Tuesday. The harness adds two things: it appends a structured result row to [`drills/drill-results.yaml`](drills/drill-results.yaml), and (for Tier 0) it restores the routing-control state at the end. Everything else is identical.

- **Tier-assignment scoring is mechanical, not negotiable.** The 5-question scorer is intentionally arithmetic — it returns a tier from a sum of five 1/2/3 scores. Discretion belongs in the *answers*, not in the formula. Negotiating an app into a lower tier ("we can't afford Tier 1, can we run it as Tier 2?") shows up as a wrong answer to Q1 or Q3, which is then visible in the portfolio YAML for anyone to review. The `tier_override` mechanism exists only for the Tier 3 case where the questionnaire's floor (score = 5) can't reach.

---

## Drill results — engagement evidence

Auto-generated from [`drills/drill-results.yaml`](drills/drill-results.yaml) (regenerated by CI):

| Tier | Workload | Measured | RTO target | Verdict |
|------|----------|---------|-----------|---------|
| 0 | payments-active-active | **26 s** | 30 s | ✅ PASS |
| 1 | core-banking | **13 min 55 s** | 15 min | ✅ PASS |
| 2 | risk-analytics | **2 h 48 min** | 4 h | ✅ PASS |

Tier 0 sub-metrics: detection 18 s · Aurora writer promotion 47 s · 100% sessions retained · idempotency duplicate-payment blocked · ARC safety rule blocked the attempt to set both controls OFF.
Tier 1 sub-metrics: Aurora promotion 47 s · DRS EC2 launch 11 min 20 s for 6 servers · 0 transactions lost · failback 1 h 22 min.
Tier 2 sub-metrics: CloudFormation 22 min · DRS recovery 18 min · RDS SQL Server restore 44 min · RPO 52 min (target 60 min).

Full breakdown in [`docs/drill-report.md`](docs/drill-report.md).

---

## Cost — typical financial services portfolio (100 apps)

| Tier | % of portfolio | Apps | $/app/month | Subtotal |
|------|---------------|------|-------------|----------|
| 0 — Active/Active | 3–5% | 3–5 | ~$750 | ~$3,000–4,000 |
| 1 — Warm Standby | 15–20% | 15–20 | ~$430 | ~$6,500–8,600 |
| 2 — Pilot Light | 35–40% | 35–40 | ~$100 | ~$3,500–4,000 |
| 3 — Backup/Restore | 40–45% | 40–45 | ~$25 | ~$1,000–1,125 |
| **Total** | 100% | 100 | ~$140 avg | **~$14,000–17,000/month** |

The small number of Tier 0 apps (3–5%) drive disproportionate value — they are the revenue core and their continuous availability protects the top line. Tier 3 apps (40–45%) take ~7% of the DR budget.

---

## Repository layout

```
aws-disaster-recovery-patterns/
├── portfolio/
│   └── sample-portfolio.yaml       15 worked applications — validated by CI
├── findings → see drill-results
├── terraform/
│   ├── modules/
│   │   ├── tier0-active-active/    Global Accelerator + ARC + lag alarms
│   │   ├── tier1-warm-standby/     Aurora GDB + Route 53 failover + DRS + alarms
│   │   ├── tier2-pilot-light/      AWS Backup CRR + DRS + CFN template URL
│   │   ├── network/                DR-region VPC scaffold
│   │   ├── iam-dr/                 IC role (MFA) + failover Lambda role + SSM Automation role
│   │   └── monitoring/             SNS topic + DR Health Monitor dashboard
│   └── environments/
│       ├── primary/                wires everything in the primary region
│       └── secondary/              hosts the SSM documents in DR region
├── ssm-documents/                  3 Automation YAML — Tier 0/1/2
├── scripts/
│   ├── assign_tier.py              5-question scorer + portfolio validator
│   ├── run_drill.py                executes a drill, appends to drill-results.yaml
│   ├── generate_drill_report.py    regenerates docs/drill-report.md
│   ├── lambda_arc_shift.py         Tier 0 — auto traffic shift on alarm
│   └── lambda_tier1_failover_trigger.py  Tier 1 — triggers SSM Automation on alarm
├── runbooks/                       4 markdown runbooks (master + per-tier)
├── drills/                         drill-results.yaml — source for the report
├── docs/                           TRD + AIG + Operational Runbook + drill-report.md
└── .github/workflows/
    └── ci.yml                      portfolio validation · drill drift · terraform · SSM YAML
```

---

## Quick start

<details>
<summary>Score an application, apply the right tier module, run a drill</summary>

```bash
# 1. Score a new application
python3 scripts/assign_tier.py score \
    --revenue-impact A --regulatory-rto A --user-count B \
    --max-rpo A --migration-strategy A
# → Score 14 / Tier 0

# 2. Add it to the portfolio
$EDITOR portfolio/sample-portfolio.yaml
python3 scripts/assign_tier.py validate-portfolio portfolio/sample-portfolio.yaml
# → ✓ All N applications validated

# 3. Apply the DR Terraform — the appropriate tier module wires up for this app
cd terraform/environments/primary
terraform init
terraform plan -out=primary.tfplan
terraform apply primary.tfplan

# 4. Validate steady-state
aws cloudwatch get-dashboard --dashboard-name DR-Health-Monitor

# 5. Quarterly: run a drill
python3 scripts/run_drill.py --tier 1 --app core-banking
python3 scripts/generate_drill_report.py   # CI does this automatically

# 6. Review the drill report
cat docs/drill-report.md
```

</details>

---

## License

[MIT](LICENSE).

---

## Author

**Vikas Jain** — Senior Cloud Architect, AWS ProServe Partner
Designed and validated these three DR patterns during enterprise banking and financial services migration engagements. The same patterns apply equally to rehosting (lift-and-shift EC2 + RDS), replatforming (managed services), and refactoring (cloud-native) workloads — the 5-question framework assigns each application to its correct tier during migration discovery.
