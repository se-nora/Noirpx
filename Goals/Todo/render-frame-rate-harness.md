---
id: render-frame-rate-harness
title: Measure end-to-end frame work at 1920x1080 on a heavy world
status: todo
priority: 34
complexity: 6
epic: performance
depends: [rendering-pipeline-foundation]
blocked-by: []
areas: [renderer, rendering, app-host, simulation-worker, tests-infra]
runner: claude
refinement-costs: 7.02
refinement-costs-architect: 2.16
refinement-costs-manager: 4.55
refinement-costs-po: 0.31
---

## Why

The rendering pipeline target of 60 FPS on M1 or later at 1920x1080 with a full world has never
been measured end to end. The debug panel's frame-work p95 times only `GameModel.update`, the
`NOIRPX_BENCHMARK=1` lighting benchmark covers lighting only and asserts no timing, and the app
records no GPU time. PLAN.md budgets p95 frame at 16.67 ms and calls it a hypothesis until measured.

## Scope

One delivery pass, in this order:

1. A fixed-seed heavy scene: one `SandboxScenario` `frame-time-stress` (dense mixed materials, lava
   or burning fuel as lights, many creatures, repeating painted blasts so debris particles stay
   alive), with its catalog line, fingerprint and content test. It is played as a real run
   (`SandboxRunner` installed through the worker's run control, its per-tick actions replayed
   cyclically), so the real camera and interpolation path is measured. Sandbox playback is not the
   measured path: `GameModel.update` returns early there and the camera is fixed. First settle what
   an authored run needs on the run path (exit, level completion, saves, keeping the player alive)
   and which content counts are reachable, then fix the minimum counts.
2. Timing hooks that read no clock when off: main-thread frame from `MetalRenderer.draw` entry to
   command commit (it already contains `GameModel.update`) minus the `frameGate` wait; GPU time per
   command buffer from its completed handler (`gpuStartTime`..`gpuEndTime`); and the CPU time of the
   particle pass inside `RenderGraph.execute`.
3. A headless command on the existing `HeadlessHost` that starts the stress run (`stress-run`) and
   one that measures (`measure frames=N warmup=M`) offscreen at `--size 1920x1080 --scale 1`,
   counting only committed world frames and counting the excluded ones. `measure` works in any
   world state.
4. A wrapper script (`scripts/frame-time-run.py`, pattern `scripts/footprint-run.py`) that runs the
   commands, records the conditions, judges validity and prints the table, with a stub-app
   self-test; then the README command and a PLAN.md Baselines row.

Report:

- Rows: main-thread CPU frame and GPU time, each p50, p95 and worst, each compared with 16.67 ms
  p95 on its own (never summed; the budget is met only if both pass), and CPU particle drawing.
  Gate wait, update and rasterize rows only where an existing timer provides them.
- Conditions: commit, build configuration, machine, OS, process priority, load average before and
  after, pixel size, columns x rows, tick range, and counts of lights, creatures, emitters and
  particles.
- `VALID` or `NOT VALID FOR BUDGET: <reasons>`: background priority, 1-minute load above half the
  core count, non-Release build, too few GPU samples. An invalid run prints its numbers with no pass
  or miss. One run is enough: no waiting for a quiet machine and no raising of process priority.
- A fixed line: `Frame work, offscreen; presentation not measured; not device evidence.` No FPS
  figure.
- Stated limits: no drawable acquisition, vsync, compositor, display pacing, thermal or iPhone
  measurement; the GPU may clock down at 60 Hz pacing; sandbox worlds (at most 512x512) do not
  cover scrolling or streaming; particle time excludes emitter building on the worker and the shared
  layer composite.

Gating: none. No test and no `checks.sh` mode runs the measurement or asserts an absolute time.
`checks.sh --full` sets `NOIRPX_BENCHMARK=1` and runs the hosted suite under load, so the
measurement is not a hosted test.

This goal owns the frame harness. `snapshot-incremental-apple-host-timing` overlaps it (offscreen
draw CPU and GPU time); that goal reuses this command and adds only publish time and the
`SimBenchmark` proxy comparison.

Out of scope: optimising anything the measurement finds, extra scenes or resolutions, run-to-run
comparison, debug panel changes, a GPU particle path, any iOS run. If the pass must shrink, any
second scene row (for example Cave Run) goes first.

## Acceptance

- `stress-run` and `measure` parse strictly: unknown, missing or out-of-range arguments exit 64
  with no side effect.
- `measure frames=N` returns exactly N world-frame CPU samples after warm-up, plus counts of
  excluded frames and of valid and rejected GPU samples. A zero or reversed GPU timestamp is
  rejected, never recorded as 0.
- With an injected clock, a delay in the frame gate appears only in gate wait, and a delay in the
  particle pass only in particle time and the totals that contain it.
- Percentiles match hand-computed values, including a single sample; zero samples is an error.
- A SwiftPM test steps `frame-time-stress` and asserts its minimum lights, creatures, debris and
  non-empty cells in view at every tick of the measured window; two runs give the same digest.
- `measure` fails with a clear message on the title screen, while loading, if the run ends, and on
  the CPU lighting fallback.
- Rendered output is byte-equal with timing on and off, and no per-pass clock is read when off.
- The wrapper self-test covers each invalid reason (numbers printed, no pass or miss) and the valid
  case (pass and miss at 16.67 ms p95, CPU and GPU separately).
- One documented command (README) prints p50, p95 and worst for `frame-time-stress`. Delivery runs
  it once end to end and opens one capture of the scene showing that it is heavy.
- A PLAN.md Baselines row records that run's numbers, machine, conditions, validity and offscreen
  limit. An invalid run completes the goal: it is recorded as invalid, PLAN.md says the frame budget
  is unverified, and `## Result` gives the exact command and quiet-machine conditions.
- A valid miss gets one follow-up Planning goal naming the scene, command, machine, missed side (CPU
  or GPU) and the largest measured cost row. An invalid run gets no optimisation goal, and none is
  queued only to obtain a valid number.
- `## Result` notes that `snapshot-incremental-apple-host-timing` should be narrowed to reuse this
  harness.

## Result
