---
id: test-suite-lane-saving
title: Keep the test lanes of checks.sh only if they save time
status: todo
priority: 6
epic: testing
depends: [test-suite-profile-and-prune, merge-gate-without-tsan-replay, checks-lanes-group-signal-survivor]
blocked-by: []
areas: [tests-infra, tooling]
runner: claude
complexity: 4
group: test-suite-quiet-timing
---

## Why

`checks.sh` runs the hosted tests, the unit test runner's self-test and the script self-tests side by side in lanes.
Their saving was only compared between runs at different load and is UNVERIFIED (`docs/test-suite-audit.md`, "The lane
comparison"). The lanes cost code and their own process cleanup, so they have to show their worth in the merge gate.

## Scope

- Compare only the lane steps of `checks.sh --merge` with the same steps run one after another, on the same commit and in
  the same cold or warm state. Build once before the pairs. A temporary switch for the series arm is allowed and is not
  committed; the measuring script stays in `.goal/`.
- Three pairs in the order AB, BA, AB. Both arms of a pair run back to back inside one heavy slot; the slot is held per
  pair, not for all three. Record `uptime` before and after each arm, and each step's time (`test-suite-quiet-timing`
  needs them). Repeat a pair whose two starting one-minute loads differ by more than 1.5 times. At most 5 attempts.
- Rule: the lanes stay only if the lane arm is faster in all three pairs and the median saving is at least 120 s.
  With fewer than 3 valid pairs, change nothing and report the saving as unverified.
- If they do not pay: run the steps in series and remove the unused lane code of `scripts/checks.sh`,
  `scripts/stop-lanes.py` and their cases in `scripts/test-checks-build-gate.sh`. `--scripts` then runs in series too. The
  separate ThreadSanitizer build step stays.

Not in scope: a quiet machine, a half-time target, timing old commits, ThreadSanitizer memory or its build, overlapping
builds (`test-suite-overlapping-builds`).

## Acceptance

- A TSV file in `docs/test-suite-audit/` lists every pair attempted: order, wall, CPU, load, step times, and whether the
  pair was valid.
- With 3 valid pairs, the outcome follows the rule: lanes kept with the saving stated, or series with no unused lane code
  left (`## Result` shows the search for its names). With fewer, `checks.sh` is unchanged and `## Result` says
  "unverified".
- `docs/test-suite-audit.md` states the outcome, and no longer calls the saving open when 3 valid pairs were measured.
- `sh scripts/test-checks-build-gate.sh` and `scripts/checks.sh <worktree> --merge` pass.

## Result

Written at delivery.
