---
id: merge-checks-run-all
title: Every merge runs every test, so main stays stable
status: inprogress
priority: 2
complexity: 7
track: infra
depends: [slow-tier-failures, full-gate-test-host-hang, save-store-test-folder]
blocked-by: []
areas: [tooling, tests-infra]
runner: claude
---

## Why

The project owner wants a stable `main`. While working, a goal pass tests what
it chooses, focused tests included. The merge runs the full suite; a failing
branch is refused and goes back to be fixed. Today merge checks run a selection:
no slow tier and at most one `AppleHostTests` class.

## Scope

- The full suite means all tests: both unit tiers, every test gated by an
  environment variable (benchmarks, ffmpeg captures), all of `AppleHostTests`,
  every script self-test, asset and repository gates, the phased replay gate
  with TSan, and the headless smoke test.
- The one exception is `iOSDeviceTests`, which needs a physical iPhone.
- Fail closed on silent gaps: the run fails when a test is skipped without an
  entry in a committed list giving the reason, when a test file belongs to no
  target, or when a test script is not called.
- `merge-goal.sh` (`~/.config/opencode/skills/noirpx-loop-v2/scripts/`) runs
  `checks.sh --full` for `--checks quick` and `--checks full` alike;
  `--checks none` stays for docs-only branches. The owner authorizes this one
  edit outside the worktree; commit it in `~/.config/opencode`, after this
  branch is on `main`.
- Do not edit agent or loop prompts: their quick intermediate checks stay.
- A longer gate must not starve concurrent merges: check `merge-goal.sh`
  retries when `main` moves during a run.
- The branch `agent/merge-checks-run-all` holds a prepared first step; read the
  worktree's `HANDOFF.md`.

## Acceptance

- One `scripts/checks.sh <worktree> --full` run executes every test in the
  repository except `iOSDeviceTests`, prints executed and skipped counts, and
  exits 0.
- Adding an unlisted `XCTSkip`, or a test file outside every target, makes it
  fail.
- A merge started with `--checks quick` runs the full suite.
- README and PLAN.md describe the gate.
- `docs/interfaces/core-grid-commands.md` states which changes require the TSan gate (`sh scripts/phased-replay-gate.sh <worktree> --tsan`).

## Result

Written at delivery.
