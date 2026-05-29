#!/usr/bin/env python3
"""
DR tier assignment scorer — implements the 5-question framework from TRD §10.1.

Given an application's answers to the 5 questions, returns the recommended DR
tier (0–3). Run in two modes:

    # Score every app in the portfolio and validate the stored `tier` matches.
    python3 scripts/assign_tier.py --validate-portfolio portfolio/sample-portfolio.yaml

    # Score one application interactively (or with arguments).
    python3 scripts/assign_tier.py --score \\
        --revenue-impact A --regulatory-rto A --user-count A \\
        --max-rpo A --migration-strategy A
"""
from __future__ import annotations

import argparse
import sys
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[1]

# TRD §10.1 — answer letter → points
SCORE_MAP = {"A": 3, "B": 2, "C": 1}

# TRD §10.1 — total → recommended tier
def tier_from_score(total: int) -> int:
    if total >= 13:
        return 0
    if total >= 9:
        return 1
    if total >= 5:
        return 2
    return 3


TIER_RTO_RPO = {
    0: ("0 (no failover)", "< 1 second"),
    1: ("≤ 15 minutes",   "≤ 1 minute"),
    2: ("≤ 4 hours",      "≤ 1 hour"),
    3: ("≤ 24 hours",     "≤ 24 hours"),
}

TIER_PATTERN = {
    0: "Multi-Site Active/Active — Global Accelerator + ARC + Aurora GDB + DynamoDB GT",
    1: "Warm Standby — Route 53 failover + Aurora GDB + AWS DRS + ECS at 50%",
    2: "Pilot Light — AWS Backup CRR + DRS replication servers + CloudFormation",
    3: "Backup & Restore — AWS Backup + S3 CRR (no always-on DR infra)",
}


def score_app(app: dict) -> tuple[int, int]:
    """Returns (total_score, recommended_tier)."""
    keys = ("revenue_impact_1h", "regulatory_rto", "realtime_user_count",
            "max_rpo", "migration_strategy")
    missing = [k for k in keys if k not in app]
    if missing:
        raise ValueError(f"{app.get('name', '?')}: missing fields {missing}")

    total = sum(SCORE_MAP[app[k]] for k in keys)
    return total, tier_from_score(total)


def validate_portfolio(path: Path) -> int:
    data = yaml.safe_load(path.read_text())
    apps = data.get("applications", [])
    errors = 0

    print(f"{'Application':<40} {'Score':>6} {'Stored':>7} {'Computed':>9}  Verdict")
    print("-" * 100)
    for app in apps:
        try:
            total, computed = score_app(app)
        except ValueError as exc:
            print(f"  ERROR: {exc}")
            errors += 1
            continue

        stored = app.get("tier")
        override = app.get("tier_override")
        effective = override if override is not None else computed

        verdict = "OK"
        if stored != effective:
            verdict = f"MISMATCH (stored={stored}, computed={computed}" + \
                      (f", override={override})" if override is not None else ")")
            errors += 1
        elif override is not None:
            verdict = f"OK (override → {override})"

        comp_display = f"{computed}{'*' if override is not None else ''}"
        print(f"{app['name']:<40} {total:>6} {stored if stored is not None else '-':>7} {comp_display:>9}  {verdict}")

    if errors == 0:
        print(f"\n✓ All {len(apps)} applications validated · scores match stored tiers")
    else:
        print(f"\n✗ {errors} mismatch(es). Fix the portfolio YAML or re-run scoring.")
    return 0 if errors == 0 else 1


def score_single(args: argparse.Namespace) -> int:
    app = {
        "revenue_impact_1h":   args.revenue_impact,
        "regulatory_rto":      args.regulatory_rto,
        "realtime_user_count": args.user_count,
        "max_rpo":             args.max_rpo,
        "migration_strategy":  args.migration_strategy,
    }
    total, tier = score_app(app)
    rto, rpo = TIER_RTO_RPO[tier]
    print(f"Score:   {total}/15")
    print(f"Tier:    {tier} — {TIER_PATTERN[tier]}")
    print(f"RTO:     {rto}")
    print(f"RPO:     {rpo}")
    return 0


def main() -> int:
    p = argparse.ArgumentParser(description=__doc__)
    sub = p.add_subparsers(dest="mode")

    val = sub.add_parser("validate-portfolio")
    val.add_argument("path", type=Path)

    score = sub.add_parser("score")
    score.add_argument("--revenue-impact",     required=True, choices=["A", "B", "C"])
    score.add_argument("--regulatory-rto",     required=True, choices=["A", "B", "C"])
    score.add_argument("--user-count",         required=True, choices=["A", "B", "C"])
    score.add_argument("--max-rpo",            required=True, choices=["A", "B", "C"])
    score.add_argument("--migration-strategy", required=True, choices=["A", "B", "C"])

    # Default behaviour for CI: validate the bundled portfolio.
    args = p.parse_args()
    if args.mode == "validate-portfolio":
        return validate_portfolio(args.path)
    if args.mode == "score":
        return score_single(args)
    print(__doc__)
    return 1


if __name__ == "__main__":
    sys.exit(main())
