---
id: phased-tsan-recurring-gate
title: Run the phased ThreadSanitizer gate on a recurring path
status: planning
priority: 30
track: perf
depends: []
blocked-by: []
areas: [tests-infra]
---

## Why
`sh scripts/phased-replay-gate.sh <wt> --tsan` (about 27 min) is a manual command. No recurring check would catch a race introduced by later work on the phased kernel or the post passes (sim-parallel-post-passes) before the host runs the phased schedule.

## Scope
Decide where the TSan gate runs: an opt-in `checks.sh` flag, the merge path for goals touching the phased kernel or threading code in `Sources/SimulationCore/Session/`, or a scheduled run. Reuse `scripts/phased-replay-gate.sh --tsan` unchanged and document the trigger rule in `docs/interfaces/core-grid-commands.md`. Out of scope: changing the phased kernel, or adding TSan to `checks.sh --quick`.

## Acceptance
- A documented trigger rule names which changes require the TSan gate.
- The chosen path invokes `sh scripts/phased-replay-gate.sh <wt> --tsan` and fails the run on a non-zero exit, shown by one deliberately failing dry run (for example a wrong expected count in a scratch copy).
- `scripts/checks.sh <wt> --quick` wall time is unchanged within noise.
