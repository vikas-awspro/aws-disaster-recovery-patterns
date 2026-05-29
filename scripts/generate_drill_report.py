#!/usr/bin/env python3
"""
Render docs/drill-report.md from drills/drill-results.yaml.

Run after each drill execution (and in CI on every push to main) so the
markdown report mirrors actual measured outcomes.
"""
from __future__ import annotations

import datetime as dt
from collections import defaultdict
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[1]


def fmt_elapsed(seconds: int | float) -> str:
    seconds = int(seconds)
    if seconds < 60:
        return f"{seconds} s"
    if seconds < 3600:
        return f"{seconds // 60} min {seconds % 60} s"
    h, rem = divmod(seconds, 3600)
    m = rem // 60
    return f"{h} h {m} min"


def main() -> None:
    data = yaml.safe_load((ROOT / "drills" / "drill-results.yaml").read_text())
    drills = data.get("drills", [])
    # YAML may parse the timestamp as a datetime; normalise to ISO string for sort + display.
    for d in drills:
        ts = d["timestamp"]
        d["timestamp"] = ts.isoformat(timespec="seconds") if hasattr(ts, "isoformat") else str(ts)
    drills.sort(key=lambda d: d["timestamp"], reverse=True)

    today = dt.date.today().isoformat()
    md = []
    md.append("# DR drill report")
    md.append("")
    md.append(f"Auto-generated from [`drills/drill-results.yaml`](../drills/drill-results.yaml) on {today}. "
              "Run [`scripts/run_drill.py`](../scripts/run_drill.py) to add a new execution.")
    md.append("")

    # Summary
    pass_count = sum(1 for d in drills if d["verdict"] == "PASS")
    md.append("## Summary")
    md.append("")
    md.append(f"| Total drills | Passed | Failed |")
    md.append(f"|---|---|---|")
    md.append(f"| {len(drills)} | {pass_count} | {len(drills) - pass_count} |")
    md.append("")

    # Per-tier latest result
    by_tier: dict[int, list[dict]] = defaultdict(list)
    for d in drills:
        by_tier[d["tier"]].append(d)

    md.append("## Latest result per tier")
    md.append("")
    md.append("| Tier | App | When | Elapsed | RTO target | Verdict |")
    md.append("|------|-----|------|---------|-----------|---------|")
    for tier in sorted(by_tier):
        latest = by_tier[tier][0]
        when = latest["timestamp"][:10]
        elapsed = fmt_elapsed(latest["elapsed_seconds"])
        target = fmt_elapsed(latest["target_rto_seconds"])
        icon = "✅" if latest["verdict"] == "PASS" else "❌"
        md.append(f"| {tier} | {latest['app']} | {when} | **{elapsed}** | {target} | {icon} {latest['verdict']} |")
    md.append("")

    # Full history
    md.append("## Full history")
    md.append("")
    md.append("| When | Tier | App | Elapsed | RTO target | Verdict | Status |")
    md.append("|------|------|-----|---------|-----------|---------|--------|")
    for d in drills:
        when = d["timestamp"][:10]
        elapsed = fmt_elapsed(d["elapsed_seconds"])
        target = fmt_elapsed(d["target_rto_seconds"])
        icon = "✅" if d["verdict"] == "PASS" else "❌"
        md.append(f"| {when} | {d['tier']} | {d['app']} | {elapsed} | {target} | {icon} {d['verdict']} | {d.get('status', '-')} |")
    md.append("")

    # Detailed notes from the most recent execution per tier
    md.append("## Per-tier drill detail")
    md.append("")
    for tier in sorted(by_tier):
        latest = by_tier[tier][0]
        md.append(f"### Tier {tier} — {latest['app']} ({latest['timestamp'][:10]})")
        md.append("")
        details = latest.get("details", {})
        if details:
            md.append("| Sub-metric | Value |")
            md.append("|------------|-------|")
            for k, v in details.items():
                md.append(f"| {k.replace('_', ' ')} | {v} |")
        else:
            md.append("_No sub-metrics recorded._")
        md.append("")

    out = ROOT / "docs" / "drill-report.md"
    out.parent.mkdir(exist_ok=True)
    out.write_text("\n".join(md) + "\n")
    print(f"[+] Wrote {out.relative_to(ROOT)} ({len(md)} lines)")


if __name__ == "__main__":
    main()
