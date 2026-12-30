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

## Result

Holding sand at radius 1 or 16, or water at radius 16, stays within the
tick-work bound in the measured scene (as does the arm with no brush). The
heaviest arm, water at radius 16, has a P95 of about 54 million instructions per
tick against a bound of 79,200,000 (about 68%). The new mode is
`SimBenchmark --held-brush` (documented in README.md). No engine or app code
changed. No measured arm is over the bound. Radius 128, which the app also
offers, was not measured; scaling the radius-16 `prelude` cost by area gives
about 215 million, so `brush-large-radius-tick-cost` (Planning) measures it and
fixes it if it is over.

Three runs on this Mac (Release build, `cave_run_512x256`, seed 42, four
workers, 600 measured ticks per arm; instructions in millions, wall time in
milliseconds; A, B and C are the three runs):

| Arm | P50 instr A / B / C | P95 instr A / B / C | P50 ms A / B / C | P95 ms A / B / C | Painted cells | Digest |
| --- | --- | --- | --- | --- | --- | --- |
| none | 10.52 / 10.55 / 10.70 | 12.50 / 12.44 / 12.61 | 1.6 / 1.7 / 1.5 | 4.0 / 4.5 / 11.9 | 0 | `9a42df1e2f75ea7e` |
| sand_r1 | 10.72 / 10.72 / 10.85 | 12.36 / 12.32 / 12.54 | 1.6 / 1.7 / 1.6 | 3.6 / 4.6 / 12.4 | 259 | `e2061ebe942be8ad` |
| sand_r16 | 28.14 / 28.15 / 28.36 | 31.15 / 31.13 / 31.40 | 3.3 / 3.5 / 3.3 | 6.8 / 9.3 / 13.4 | 5796 | `d355f3a1229eae63` |
| water_r16 | 45.28 / 45.20 / 45.41 | 54.04 / 54.06 / 54.20 | 5.1 / 5.5 / 3.4 | 10.8 / 19.8 / 5.5 | 7342 | `2239e32e56fc221d` |

| Run | Load averages before | Load averages after |
| --- | --- | --- |
| A | 78.35 67.63 70.18 | 84.90 70.06 70.98 |
| B | 84.90 70.06 70.98 | 92.89 73.10 72.05 |
| C | 46.04 64.41 73.62 | 45.26 63.07 72.93 |

Every run exited 0 with `WITHIN_BOUND=yes` and `DIGEST_MATCH=yes` in every arm;
painted cell counts and digests were the same in all three. An earlier fourth
run gave the same verdicts but has no load reading, so it is not in the table.
Wall times were measured on a heavily loaded machine and are information only:
they do not say whether the earlier 40 ms and 24 ms readings were load.

The brush cursor zigzags at 30 to 54 cells beside the character. At 18 cells the
water arm completed the level at tick 140, with the character low in the world
(probably because the water replaced the ground under it), so the measured ticks
would not all have been play; 30 was the smallest offset tried at which all
painting arms kept playing.

Not verified: brush radii above 16 (the app goes up to 128), other materials and
other cursor paths; iOS build and any device performance (these are Mac figures,
not iPhone evidence); the full 600 ticks on any seed but 42. The verdict counts
instructions, so it does not rule out slow wall-clock ticks from memory stalls
or waiting. No showcase scenario: this is a performance goal with no visible
change.
