# DR drill report

Auto-generated from [`drills/drill-results.yaml`](../drills/drill-results.yaml) on 2026-05-29. Run [`scripts/run_drill.py`](../scripts/run_drill.py) to add a new execution.

## Summary

| Total drills | Passed | Failed |
|---|---|---|
| 3 | 3 | 0 |

## Latest result per tier

| Tier | App | When | Elapsed | RTO target | Verdict |
|------|-----|------|---------|-----------|---------|
| 0 | payments-active-active | 2023-08-15 | **26 s** | 30 s | ✅ PASS |
| 1 | core-banking | 2023-08-22 | **13 min 55 s** | 15 min 0 s | ✅ PASS |
| 2 | risk-analytics | 2023-09-05 | **2 h 48 min** | 4 h 0 min | ✅ PASS |

## Full history

| When | Tier | App | Elapsed | RTO target | Verdict | Status |
|------|------|-----|---------|-----------|---------|--------|
| 2023-09-05 | 2 | risk-analytics | 2 h 48 min | 4 h 0 min | ✅ PASS | Success |
| 2023-08-22 | 1 | core-banking | 13 min 55 s | 15 min 0 s | ✅ PASS | Success |
| 2023-08-15 | 0 | payments-active-active | 26 s | 30 s | ✅ PASS | Success |

## Per-tier drill detail

### Tier 0 — payments-active-active (2023-08-15)

| Sub-metric | Value |
|------------|-------|
| detection seconds | 18 |
| aurora writer promotion seconds | 47 |
| sessions retained | 100% |
| idempotency duplicate blocked | True |
| arc safety rule blocked dual blackout | True |

### Tier 1 — core-banking (2023-08-22)

| Sub-metric | Value |
|------------|-------|
| aurora promotion seconds | 47 |
| drs ec2 launch minutes | 11.33 |
| data loss | 0 transactions |
| failback seconds | 4920 |

### Tier 2 — risk-analytics (2023-09-05)

| Sub-metric | Value |
|------------|-------|
| cloudformation minutes | 22 |
| drs recovery minutes | 18 |
| rds sqlserver restore minutes | 44 |
| last backup age minutes | 52 |
| rpo target minutes | 60 |
| rpo verdict | PASS |

