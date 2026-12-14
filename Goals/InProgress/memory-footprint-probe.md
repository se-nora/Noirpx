---
id: memory-footprint-probe
title: Headless sessions report the app's own physical footprint
status: inprogress
priority: 2
complexity: 4
track: infra
depends: []
blocked-by: []
areas: [app-host, tooling]
runner: claude
---

## Why

`snapshot-allocation-churn` merged without its "footprint under 2 GB after 7
minutes" check, because `footprint`, `vmmap` and `heap` are denied in
unattended runs. The 84 GB footprint is the reported symptom. Until the app
reports its own footprint, no pass can show whether it is gone.

## Scope

- AppleHost (never SimulationCore) reads the process's physical footprint,
  current and lifetime peak, from the kernel's task VM info: the value the
  `footprint` tool reports.
- The headless session's state reply includes both values in bytes.
- A script drives `goto cave-run` and `goto streamed-run` for 7 minutes with a
  repeatable input sequence that keeps materials moving. It records both
  values at the start and at minute 7, plus `appScreen` throughout.
- Out of scope: changing memory behaviour, the windowed debug overlay, iOS.

## Acceptance

- A test allocates and touches 256 MB in-process. The reported current
  footprint rises by at least 200 MB, and the peak never falls below the
  current value. The test fails closed when the kernel call fails.
- The headless state reply carries the current and peak footprint. The
  script fails if either is missing or zero.
- Release build of current `main`, cave and streamed, 7 minutes each, with
  `screen=playing` at every sample: current and peak at start and minute 7
  are recorded in `## Result` and PLAN.md. Both values must be under 2 GB.
  If not, the Result says so and a perf goal is filed with the numbers.
- Baseline: the same script on `bbb49d84` (pre-churn-fix) with only the probe
  change applied in a scratch worktree, reported beside the numbers above.
  If the baseline stays under 2 GB, the Result says plainly that the headless
  proxy does not reproduce the 84 GB symptom.
- Only the sessions this pass started are stopped, and they are verified to
  have exited.
