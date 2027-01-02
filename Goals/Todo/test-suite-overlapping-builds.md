---
id: test-suite-overlapping-builds
title: Run two builds of checks.sh at the same time if that saves time
status: todo
priority: 8
epic: testing
depends: [test-suite-profile-and-prune, merge-gate-without-tsan-replay, test-suite-lane-saving]
blocked-by: []
areas: [tests-infra, tooling]
runner: claude
complexity: 5
refinement-costs: 3.42
refinement-costs-architect: 0.71
refinement-costs-manager: 2.36
refinement-costs-po: 0.35
---

## Why

The builds of the merge checks run one after another: 536 s in the after run of `test-suite-profile-and-prune`, not
counting its iOS Simulator and ThreadSanitizer builds (loaded, indicative only). Their output directories differ, so two
could run at once. Each build already uses several cores, so the saving is uncertain and is measured before anything
changes.

## Scope

- The builds of `checks.sh --merge` only: macOS app, package release, hosted-test build, smoke build. At most two
  at once.
- Prototype first, outside `checks.sh`, in two states: cold, and after a one-line change in `Sources/SimulationCore`.
  Record peak memory.
- Change `checks.sh` only if the rule in Acceptance is met. If builds overlap, define how much free memory they need and
  build in series below it.
- `test-suite-lane-saving` has settled whether `checks.sh` keeps any code that runs steps side by side; build on what it
  left.
- The iOS Simulator and TSan builds, which only `--full` runs, stay alone and unchanged. Narrowing the
  TSan build to `SimulationCoreTests` is dropped: merges no longer run it.
- Update rows (c) "overlapping the builds" and (e) "building only `SimulationCoreTests` for TSan" of the table in
  `docs/test-suite-audit.md`.

Not in scope: more than two builds at once, warning gates for builds that have none, compiler settings, the test lanes,
test changes.

## Acceptance

- A TSV file in `docs/test-suite-audit/` lists every pair measured: state, order, wall, CPU, load, peak memory.
- Builds overlap in `checks.sh` only if, after the `SimulationCore` change, every overlapped pair is faster than the same
  pair in series and the median saving is at least 120 s, and the cold median is not slower. Otherwise `checks.sh` is
  unchanged and the table is the delivery.
- If builds overlap:
  - the macOS and package release builds keep their own log, failure marker and `scripts/warning-gate.py` call, and
    a self-test shows that a warning in either overlapping build fails the run;
  - a self-test shows that a failing or timed-out build stops the other, keeps its exit code and leaves no process;
  - a self-test with too little free memory shows the builds run in series.
- The step parity cases of `scripts/test-checks-build-gate.sh` pass, and `scripts/checks.sh <worktree> --merge` passes.

## Result

Written at delivery.
