# GUI test plan

- `test-plan.json` — the test cases (single source of truth). `GUI-TestPlan.md` is generated from it.
- `testplan.py` — creates run files, records results, summarizes and compares runs.
- `results/<timestamp>.json` — one file per run, committed so runs can be compared later.

## Doing a run

```sh
RUN=$(python3 -I TestPlan/testplan.py new --note "after follow-button fix")
# For each case in GUI-TestPlan.md, run it in the simulator, then record it right away:
python3 -I TestPlan/testplan.py set $RUN HOME-01 PASS
python3 -I TestPlan/testplan.py set $RUN PROF-02 FAIL "Replies tab keeps showing Posts list"
python3 -I TestPlan/testplan.py summary $RUN
```

Statuses: `PASS`, `FAIL`, `BLOCKED` (could not be tested, e.g. no suitable data), `SKIPPED`, `NOT_RUN`.
Each run records the git commit, whether the tree was dirty, and the device.

## Comparing runs

```sh
python3 -I TestPlan/testplan.py compare              # last two runs
python3 -I TestPlan/testplan.py compare OLD NEW      # specific runs
```

Lists regressions (PASS → FAIL), fixes (FAIL → PASS) and other changes, and exits with status 1 if there are regressions.

## Editing the plan

Edit `test-plan.json`, then `python3 -I TestPlan/testplan.py render`. Add new case IDs rather than renumbering so runs stay comparable; cases missing from an older run show as `(absent)` in comparisons.
