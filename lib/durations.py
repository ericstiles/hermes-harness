#!/usr/bin/env python3
"""Per-bead run durations (bead d5u). `record` appends one JSON line; `summary` sums the lines per bead.

  durations.py record FILE ISSUE START_ISO END_ISO ELAPSED_S RESULT RUN_LOG MODEL PR   (PR empty = null)
  durations.py summary [--since ISO] FILE
"""
import json
import sys
from datetime import datetime


def fmt(seconds: int) -> str:  # the same style as hh_elapsed: 38s | 41m12s | 2h05m
    if seconds < 60:
        return f"{seconds}s"
    if seconds < 3600:
        return f"{seconds // 60}m{seconds % 60:02d}s"
    return f"{seconds // 3600}h{seconds % 3600 // 60:02d}m"


def record(args: list[str]) -> int:
    path, issue, start, end, elapsed, result, run_log, model, pr = args
    line = {
        "issue": issue or None, "start": start, "end": end, "elapsed_s": int(elapsed), "result": result,
        "pr": int(pr) if pr.isdigit() else None, "run_log": run_log, "model": model or None,
        "relaunch_reason": None,  # shortcut: not known inside hermes-run yet, see the bead notes
    }
    with open(path, "a", encoding="utf-8") as f:
        f.write(json.dumps(line) + "\n")
    return 0


def summary(args: list[str]) -> int:
    since = None
    if args[:1] == ["--since"]:
        since, args = datetime.fromisoformat(args[1]), args[2:]
    rows: dict[str, dict] = {}
    for raw in open(args[0], encoding="utf-8"):
        try:
            rec = json.loads(raw)
            start = datetime.fromisoformat(rec["start"])
        except (ValueError, KeyError):
            print(f"skipped an unreadable line: {raw.strip()[:60]}", file=sys.stderr)
            continue
        if since and start.replace(tzinfo=None) < since.replace(tzinfo=None):
            continue
        row = rows.setdefault(rec.get("issue") or "unknown", {"runs": 0, "total": 0})
        row.update(runs=row["runs"] + 1, total=row["total"] + int(rec.get("elapsed_s", 0)), result=rec.get("result"))
    for issue, row in sorted(rows.items(), key=lambda kv: -kv[1]["total"]):
        print(f"{issue} {row['runs']} runs {fmt(row['total'])} {row['result']}")
    return 0


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else ""
    sys.exit({"record": record, "summary": summary}.get(cmd, lambda a: print(__doc__) or 2)(sys.argv[2:]))
