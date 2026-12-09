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

`scripts/checks.sh --full` now runs every test except `iOSDeviceTests`. Last
full run on this branch: exit 0 in 2450 s under load; `test counts` printed
`executed: 2188 unit tests (2157 XCTest passed, 31 Swift Testing), 382 hosted
tests` and `skipped: 1 unit, 0 hosted` (skips are not counted as executed).

- Covered: both unit tiers with `NOIRPX_SLOW_TESTS` and
  `NOIRPX_BENCHMARK` set; all of `AppleHostTests` on a Release build under the
  hosted-test watchdog; every script self-test; audio assets; the replay gate;
  the phased replay gate with ThreadSanitizer; the headless smoke test (on a
  plain Release build, since the test-host build cannot be launched alone).
- Fail closed: `scripts/check-test-inventory.py` (self-test
  `scripts/test-check-test-inventory.sh`, 13 cases) fails on a skip point with
  no row in `Tests/skip-list.tsv`, a test file in no target, a test script
  `checks.sh` never calls, or a stale list row. `--quick` runs it too.
  `scripts/summarize-test-logs.py` prints the executed and skipped counts.
- `merge-goal.sh` (outside this repo, committed in `~/.config/opencode`):
  `--checks quick` and `--checks full` both run `checks.sh --full` under the
  checks slot; `none` is unchanged. A Goals-only move of main still reuses a
  passed run, but a delivery commit changes `MARKETING_VERSION`, so any
  other merge that lands during the roughly 40 minute run makes the next
  attempt run the gate again (up to `--attempts`); the two checks slots bound
  the load, not the odds of a retry.
- Broken tests found and fixed on the way: `verify_audio_assets.py` still
  forbade `Assets/audio/music/`; `testSaveQuitSuccessGoesToTitle` expected the
  old error to survive opening the save picker (`5c1539a8` clears it on
  purpose). Two slow-tier streaming tests (`StreamedWorld*SlowTests`) fail on
  their P95 tick ceilings when the machine's load average is above about 100
  and pass alone; they are load-sensitive, not changed.
- README, PLAN.md and `docs/interfaces/core-grid-commands.md` describe the
  gate and which changes need the TSan gate.
- No showcase scenario: tooling and tests only.
