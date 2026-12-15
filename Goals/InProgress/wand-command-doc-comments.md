---
id: wand-command-doc-comments
title: Wand command doc comments name the run as the wand's owner
status: inprogress
priority: 80
complexity: 1
track: infra
depends: []
blocked-by: []
areas: [simulation-worker]
runner: claude
---

## Why

`AppleHost/InputSlot.swift` describes `.discardWandEdit(preEditWand:)` as
"restores pre-edit wand on worker" and `.commitWandEdit` as committing "to
authoritative wand". In a Cave Run, `CaveRun.wands[0]` owns the slots and
selected slot: commit changes the run first, and discard ignores the payload and
re-aligns the controller with the run. Only a streamed run still uses
`preEditWand`. The comments send readers to the wrong owner.

## Scope

- Rewrite the two doc comments on `SimulationCommand.commitWandEdit` and
  `.discardWandEdit` in `AppleHost/InputSlot.swift` to say: in a Cave Run the
  run owns the wand (commit writes the run, then the worker mirrors; discard
  ignores the payload and restores from the run); a streamed run acts on the
  worker's `WandController` and uses `preEditWand`.
- README.md's sentence listing the hosted suites `scripts/checks.sh --full`
  runs (around README.md:255) names five suites; add
  `WorkerWandOwnershipTests` (the run owns the active wand, the worker mirrors
  its slots) so it matches `scripts/checks.sh`.
- No code, payload or behavior change.

## Acceptance

- `grep -n "restores pre-edit wand on worker" AppleHost/InputSlot.swift`
  returns nothing.
- `grep -n "CaveRun" AppleHost/InputSlot.swift` shows the new wording on both
  commands.
- `grep -n "WorkerWandOwnershipTests" README.md` returns the suite list line.
- `git diff --stat main` touches only `AppleHost/InputSlot.swift` and
  `README.md`.
- `scripts/checks.sh <worktree> --quick` passes; macOS app builds.
- Showcase: none, docs-only comment change.

## Result

The doc comments on `SimulationCommand.commitWandEdit` and `.discardWandEdit`
in `AppleHost/InputSlot.swift` now describe the Cave Run path (the run owns the
wand, the worker mirrors or re-aligns from it) and the streamed-run path (the
worker's `WandController`, `preEditWand` on discard). Comment lines only; no
code, payload or behavior change.

The README bullet and its `grep -n "WorkerWandOwnershipTests" README.md`
acceptance line were dropped as obsolete: README.md no longer lists single
hosted suites and says `--full` runs all of `AppleHostTests`, which matches
`-only-testing:AppleHostTests` in `scripts/checks.sh`. The diff therefore
touches only `AppleHost/InputSlot.swift` apart from goal bookkeeping.

Checks on the branch: `NOIRPX_WARNING_GATE=1 scripts/checks.sh <worktree>
--quick` passed (macOS and iOS simulator builds, warning gate, XCTest 3172
passed and 45 skipped, Swift Testing 31 passed). Visual check: Release launch
into `cave-run`, one capture.

Showcase: none, comment-only change.

Unverified: wand commit and discard were not exercised in the running app (the
visual check is a launch and render smoke check); no physical iPhone run.
