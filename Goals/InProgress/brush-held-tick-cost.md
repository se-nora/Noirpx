---
id: brush-held-tick-cost
title: Measure the tick cost of a held material brush
status: inprogress
priority: 40
complexity: 4
track: perf
depends: [remove-inputpayload-shim]
blocked-by: []
areas: [perf]
runner: claude
refinement-costs: 1.83
refinement-costs-general-purpose: 1.35
refinement-costs-manager: 0.48
---

## Why

Painting is something a player holds down for seconds, and the game ticks at 60
Hz (PLAN.md, fixed tick). One headless session in `remove-inputpayload-shim` read
a worker tick p95 of about 13 ms before the brush, then about 40 ms and about 24
ms. That is wall time, load was not recorded, and the budget at 60 Hz is 16.7
ms. Nobody knows whether painting really costs that much.

## Scope

The worker's tick time covers only `run.advance`
(`AppleHost/SimulationWorker.swift`, `tickStartUs`), and the held brush is one
`enqueuePaintStroke` dab at the cursor cell before it
(`BrushAction.held`, `Sources/GamePresentation/PaintedBlastTrail.swift`). So a
core benchmark reproduces the timed work exactly, without wall-clock noise.

- New exclusive `SimBenchmark --held-brush` mode (`CommandLineMode.swift`): the
  `cave_run_512x256` scene on four workers, with arms `none`, sand at radius 1
  (the app's default), sand at radius 16 and water at radius 16.
- In the painting arms, every measured tick sends one `BrushAction.held` result
  to `CaveRun.enqueuePaintStroke`. The cursor follows a fixed, integer zigzag
  in open space near the character, so the brush keeps painting new cells.
- Per arm: P50 and P95 instructions per tick (`TickWorkMeter`), P50 and P95 wall
  time, painted cell count, final digest, and the per-pass rows of the tick pass
  hook (the material passes, `tableCommit`, the run logic rows).
- Judge against the repo's tick-work bound of 79,200,000 instructions, the 8 ms
  budget that `--streaming-priority` asserts
  (`StreamingBenchmark.swift`, `referenceInstructionsPerCPUMicrosecond`).
  Wall times are recorded for information only.
- If every arm's P95 is within the bound, the goal ends with the mode and the
  figures; no engine code changes. If an arm is above it, name the pass with the
  most instructions above the `none` arm and add a goal file in
  `Goals/Planning/` to fix it. This goal fixes nothing.
- No comparison with the build before `remove-inputpayload-shim`: that merge
  changed where the brush input comes from, not the stroke the worker enqueues.

Out of scope: brush behaviour, the explosion brush, snapshot publication and
rendering, the streamed world.

## Acceptance

- [ ] `.build/release/SimBenchmark --held-brush` prints the figures above for
      all four arms. An unreadable instruction counter or an arm that paints no
      cell exits non-zero.
- [ ] `SimBenchmarkCommandLineModeTests` covers the flag and its exclusivity.
- [ ] A test runs each arm for a few ticks twice, and on 1 and 4 workers, and
      gets equal digests; the painting arms' digests differ from `none`.
- [ ] `## Result` holds the table from three runs with their load averages, and
      says whether every arm is within the bound or which pass is over and which
      follow-up file exists.
- [ ] README.md documents the mode.
