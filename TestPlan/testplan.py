#!/usr/bin/env python3
"""Manage GUI test runs for MastoFree.

  testplan.py new [--device NAME] [--note TEXT]   create a run file with every case NOT_RUN
  testplan.py set RUN ID STATUS [NOTES]           record a result (RUN may be 'latest')
  testplan.py summary [RUN]                       print totals and failures
  testplan.py compare [OLD [NEW]]                 diff two runs (default: the last two)
  testplan.py render                              regenerate GUI-TestPlan.md from test-plan.json

Run files live in TestPlan/results/<timestamp>.json. Run with: python3 -I TestPlan/testplan.py ...
"""
import argparse
import json
import subprocess
import sys
from datetime import datetime
from pathlib import Path

HERE = Path(__file__).resolve().parent
PLAN = HERE / "test-plan.json"
RESULTS = HERE / "results"
STATUSES = ["PASS", "FAIL", "BLOCKED", "SKIPPED", "NOT_RUN"]


def load_plan():
    return json.loads(PLAN.read_text())


def git(*args):
    try:
        return subprocess.run(["git", "-C", str(HERE.parent), *args], capture_output=True, text=True, check=True).stdout.strip()
    except Exception:
        return ""


def resolve(name):
    runs = sorted(RESULTS.glob("*.json"))
    if name in (None, "latest"):
        if not runs:
            sys.exit("No runs yet. Create one with: testplan.py new")
        return runs[-1]
    path = RESULTS / (name if name.endswith(".json") else name + ".json")
    if not path.exists():
        sys.exit(f"Run not found: {name}")
    return path


def cmd_new(args):
    RESULTS.mkdir(exist_ok=True)
    plan = load_plan()
    now = datetime.now()
    run_id = now.strftime("%Y%m%d-%H%M%S")
    run = {
        "run_id": run_id,
        "started": now.isoformat(timespec="seconds"),
        "plan_version": plan["version"],
        "git_commit": git("rev-parse", "--short", "HEAD"),
        "git_dirty": bool(git("status", "--porcelain")),
        "device": args.device or plan["environment"]["device"],
        "note": args.note or "",
        "results": {c["id"]: {"status": "NOT_RUN", "notes": "", "updated": None} for c in plan["cases"]},
    }
    path = RESULTS / f"{run_id}.json"
    path.write_text(json.dumps(run, indent=2) + "\n")
    print(run_id)


def cmd_set(args):
    path = resolve(args.run)
    run = json.loads(path.read_text())
    status = args.status.upper()
    if status not in STATUSES:
        sys.exit(f"Status must be one of {', '.join(STATUSES)}")
    if args.id not in run["results"]:
        sys.exit(f"Unknown case id: {args.id}")
    run["results"][args.id] = {
        "status": status,
        "notes": args.notes or "",
        "updated": datetime.now().isoformat(timespec="seconds"),
    }
    path.write_text(json.dumps(run, indent=2) + "\n")
    print(f"{args.id}: {status}")


def counts(run):
    totals = {s: 0 for s in STATUSES}
    for r in run["results"].values():
        totals[r["status"]] += 1
    return totals


def cmd_summary(args):
    path = resolve(args.run)
    run = json.loads(path.read_text())
    plan = {c["id"]: c for c in load_plan()["cases"]}
    print(f"Run {run['run_id']}  commit {run['git_commit']}{'+dirty' if run['git_dirty'] else ''}  {run['device']}")
    if run["note"]:
        print(f"Note: {run['note']}")
    print("  ".join(f"{k}={v}" for k, v in counts(run).items()))
    for cid, r in run["results"].items():
        if r["status"] in ("FAIL", "BLOCKED"):
            title = plan.get(cid, {}).get("title", "")
            print(f"  {r['status']:7} {cid} {title}: {r['notes']}")


def cmd_compare(args):
    runs = sorted(RESULTS.glob("*.json"))
    if args.old and args.new:
        old_path, new_path = resolve(args.old), resolve(args.new)
    elif args.old:
        old_path, new_path = resolve(args.old), runs[-1]
    else:
        if len(runs) < 2:
            sys.exit("Need at least two runs to compare.")
        old_path, new_path = runs[-2], runs[-1]
    old, new = json.loads(old_path.read_text()), json.loads(new_path.read_text())
    plan = {c["id"]: c for c in load_plan()["cases"]}
    print(f"OLD {old['run_id']} (commit {old['git_commit']})   NEW {new['run_id']} (commit {new['git_commit']})")
    print("old: " + "  ".join(f"{k}={v}" for k, v in counts(old).items()))
    print("new: " + "  ".join(f"{k}={v}" for k, v in counts(new).items()))

    regressions, fixes, other = [], [], []
    for cid in sorted(set(old["results"]) | set(new["results"])):
        o = old["results"].get(cid, {}).get("status", "(absent)")
        n = new["results"].get(cid, {}).get("status", "(absent)")
        if o == n:
            continue
        line = f"  {cid:9} {o:8} -> {n:8} {plan.get(cid, {}).get('title', '')}"
        note = new["results"].get(cid, {}).get("notes", "")
        if note:
            line += f"\n{'':14}{note}"
        if o == "PASS" and n == "FAIL":
            regressions.append(line)
        elif o == "FAIL" and n == "PASS":
            fixes.append(line)
        else:
            other.append(line)
    for title, lines in (("REGRESSIONS (PASS -> FAIL)", regressions), ("FIXED (FAIL -> PASS)", fixes), ("OTHER CHANGES", other)):
        print(f"\n{title}: {len(lines)}")
        print("\n".join(lines))
    sys.exit(1 if regressions else 0)


def cmd_render(_):
    plan = load_plan()
    out = [f"# {plan['name']}", "", "_Generated from `test-plan.json` by `testplan.py render`. Edit the JSON, not this file._", "",
           f"**Device:** {plan['environment']['device']}  ", f"**Account:** {plan['environment']['account']}", "", "## Rules", ""]
    out += [f"- {r}" for r in plan["environment"]["rules"]]
    area = None
    for c in plan["cases"]:
        if c["area"] != area:
            area = c["area"]
            out += ["", f"## {area}", ""]
        out += [f"### {c['id']} — {c['title']}", "", "Steps:"]
        out += [f"{i}. {s}" for i, s in enumerate(c["steps"], 1)]
        out += ["", f"Expected: {c['expected']}", ""]
    (HERE / "GUI-TestPlan.md").write_text("\n".join(out) + "\n")
    print("Wrote GUI-TestPlan.md")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("new"); p.add_argument("--device"); p.add_argument("--note"); p.set_defaults(fn=cmd_new)
    p = sub.add_parser("set"); p.add_argument("run"); p.add_argument("id"); p.add_argument("status"); p.add_argument("notes", nargs="?"); p.set_defaults(fn=cmd_set)
    p = sub.add_parser("summary"); p.add_argument("run", nargs="?"); p.set_defaults(fn=cmd_summary)
    p = sub.add_parser("compare"); p.add_argument("old", nargs="?"); p.add_argument("new", nargs="?"); p.set_defaults(fn=cmd_compare)
    p = sub.add_parser("render"); p.set_defaults(fn=cmd_render)
    args = parser.parse_args()
    args.fn(args)


if __name__ == "__main__":
    main()
