---
id: test-suite-overlapping-builds
title: Overlap the builds of checks.sh and narrow the TSan build
status: planning
priority: 6
track: tooling
depends: [test-suite-profile-and-prune]
blocked-by: []
areas: [tests-infra, tooling]
runner: claude
complexity: 7
---

## Why

The builds of `checks.sh --full` run one after another: 1373 s in the after run of `test-suite-profile-and-prune`
(loaded, indicative only), of which the ThreadSanitizer build is 632 s. The baseline run had 1197 s, with about 395 s
of TSan build inside its TSan step (from the goal's spec; source log not kept; `docs/test-suite-audit.md`).

## Scope

- Run independent builds at the same time (macOS app, iOS Simulator app, package release, hosted-test build, smoke
  build, TSan build), within the memory headroom gate and the warning gate, which reads each build's log.
- Build only `SimulationCoreTests` for ThreadSanitizer if the gate's filter still finds the same 8 tests.
- The saving of both is unknown. Measure it first, with the machine's load recorded, and drop what does not save.

Out of scope: the test lanes, test changes.

## Acceptance

- Each change is its own commit with its measured saving; a change with no saving is reverted.
- The TSan gate keeps its sanitizer flags and its test count.
- Every build's warnings still reach `scripts/warning-gate.py`, and `scripts/checks.sh --full` passes.

## Result

Written at delivery.
