---
id: snapshot-incremental-apple-host-timing
title: Measure real MetalRenderer.draw and SnapshotBundle publish against the 2 ms budgets
status: todo
priority: 40
complexity: 5
epic: performance
depends: [snapshot-incremental-6-perf-tests, renderer-atlas-effective-incremental, snapshot-publisher]
blocked-by: []
areas: [renderer, app-host, tests-infra]
runner: claude
refinement-costs: 0.64
refinement-costs-general-purpose: 0.63
refinement-costs-manager: 0.01
---

## Why

PLAN.md sets 2 ms budgets for renderer draw and for `SnapshotBundle`
publication and records both as not verified. `SimBenchmark --incremental`
reports only proxies: a `SimulationCore` publish proxy and a CPU rasterization
proxy that leaves out texture upload, the viewport composite, the render
graph, lighting, Metal encoding and the GPU. The Apple host is not a SwiftPM
target, so the benchmark cannot reach `MetalRenderer.draw` or
`SnapshotPublisher.publish`. Decisions about render work (PLAN.md pillar 7, M3) rest
on numbers that do not include the real frame.

It follows `renderer-atlas-effective-incremental` because that goal replaces
the material path of `draw`; numbers taken before it describe code that goes
away.

## Scope

- A measurement harness on the Apple host side, opt-in and outside the default
  test run (an environment switch in the style of `NOIRPX_BENCHMARK=1`, or a
  headless host command), that needs a Metal device and renders into an
  offscreen target through the renderer's frame-target provider.
- Scene: the `cave_run` scene used by `SimBenchmark --incremental`, same seed
  and viewport, at least 300 measured frames after warm-up, driven tick by
  tick so every frame draws a new snapshot.
- Reported per run, as P50, P95 and maximum:
  - `SnapshotPublisher.publish` on the worker's thread (publish);
  - `MetalRenderer.draw` CPU time (entry to commit);
  - GPU time of the frame's command buffer (`gpuStartTime` to `gpuEndTime`);
  - the `SimBenchmark --incremental` proxies from the same session, so PLAN.md
    can state how far the proxies are from the real numbers.
- PLAN.md Baselines records the values as local Mac numbers and states for
  each of the two budgets whether it holds locally; the "not verified" wording
  is replaced by the measured statement. README documents the command.

Non-goals: a wall-clock gate in tests or in `checks.sh`, optimizing either
path (a miss becomes a new Planning goal named in `## Result`), iPhone or
simulator numbers (device runs are the project owner's call), lighting kernel
timing (covered by `LightingBenchmarkTests`).

## Acceptance

- One documented command, run from the worktree in Release, prints the P50,
  P95 and maximum values listed in Scope; two consecutive runs are in
  `## Result` and their P50 values agree within the run-to-run spread that
  `## Result` states.
- The harness measures the code the app runs: it calls `MetalRenderer.draw`
  and `SnapshotPublisher.publish` themselves, not copies, and `## Result` cites the
  call sites.
- The default `scripts/checks.sh --quick` and `--full` runs do not execute the
  measurement and pass.
- PLAN.md Baselines holds the table and the two budget statements; README
  holds the command.
- Tooling and measurement only: no showcase scenario.

## Result

Written at delivery.
