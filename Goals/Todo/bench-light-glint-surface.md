---
id: bench-light-glint-surface
title: The lighting benchmark times a lit water surface
status: todo
priority: 55
complexity: 4
epic: performance
depends: [light-water-glint]
blocked-by: []
areas: [rendering, benchmarks]
runner: claude
refinement-costs: 1.60
refinement-costs-architect: 0.82
refinement-costs-manager: 0.78
---

## Why

The `LightingBenchmarkTests` cave view holds no glinting cell
(`glint_surface_texels=0`), so the 10% GPU budget of `light-water-glint` covered
the glint mask read and its branch but not the per-light glint term. A later
change to that term could slow pools unnoticed. The machine's GPU timing is
bimodal in the cave (about 3.2 ms and 5.1 ms); the existing 8/10 ms mode helpers
cannot see it, so a single-pass percentage is unreliable and the result must be
reported per timing mode.

## Scope

Test code and PLAN.md only: no lighting math, shader, `LightGlintMask` or app
change.

- `LightingCaveScene` (Tests/GamePresentationTests/LightingTests.swift): replace
  `init(withLavaBlock:)` with `init(block: Block)`, `enum Block { none, lava,
  waterPool }`, and update its three call sites (LightingTests.swift around
  :864 and :869, LightingMetalTests.swift:807). `waterPool` reuses the lava
  paint loop (batches within `maxSpellCommandsPerTick`, physics parked on
  `ChunkRegion(x: 1000...1000, ...)`): clear a 120x28 empty pocket east of the
  camera centre (x in `center.x..<center.x+120`, y in
  `(center.y-24)..<(center.y+4)`), then paint water in the 12 rows below it
  (y in `(center.y-36)..<(center.y-24)`), giving an open lit water surface. If
  the empty command does not erase a cell, use a placement that does. Add
  `SharedLightingCave.water`. Existing cave and lava digests stay unchanged.
- Fast parity test `testKernelMatchesCPUWaterFrame` using
  `assertKernelMatchesCPU` (within 2/255), asserting surface texels > 0. No
  golden digest for the water scene.
- Benchmark (`LightingBenchmarkTests.testLightingPassTimings`): add `"water"` to
  the scene loop, print histograms for cave and water (`scene != "lava"`), and
  add `scene=` to the `emitVariantStats` labels.
- A/B by input: shipping pipeline with the real glint mask versus the same
  pipeline with a surface-cleared mask (surface bit cleared, self-light-floor
  bit kept), not a shader-source edit that a compiler could fold. Generalise
  `runAlternatingPair` to carry a per-entry glint array, run 100 alternating-order
  rounds, and add `emitPairedRatioStats` (per-round ratio median and quartiles,
  rounds split at 4.2 ms into fast, slow and mixed).
- New log lines:
  - `LIGHTING_BENCH_GLINT_CHECK scene=water surface_texels= glinting_texels=
    max_lights_on_surface= gpu_cleared_differing_bytes= parity_max_diff=`
  - `LIGHTING_BENCH_GLINT_PAIR scene=water rounds=100 shipping_p50= cleared_p50=
    ratio_median= ratio_q1= ratio_q3= fast_rounds= fast_ratio_median=
    slow_rounds= slow_ratio_median= mixed_rounds= split_ms=4.2`
- Non-timing asserts in the benchmark only: `surface_texels >= 120`,
  `glinting_texels > 0` (CPU light map bytes differ between the real and the
  surface-cleared mask), `gpu_cleared_differing_bytes > 0`. No new `XCTSkip`
  site (Tests/skip-list.tsv unchanged). `scripts/checks.sh --full` sets
  NOIRPX_BENCHMARK=1, so these gate full runs. It also sets NOIRPX_BENCHMARK_GATE=1
  (as `--rerun` does), under which the benchmark takes one sample and no warm-up: the new
  scene keeps that path, and a run by hand keeps the full samples.
- PLAN.md: under "Lighting pass baseline (water glint)" replace the one-off A/B
  paragraph with the in-repo measurement: the water row, GPU p50 next to the
  cave, the paired ratio median and quartiles per timing mode, CPU mask and
  light map p50, and machine load. The delivery pass takes the measurement
  itself in Release with NOIRPX_BENCHMARK=1.
- Out of scope: any timing threshold or gate, lava or emitter-merge benchmarks,
  a showcase scenario (benchmark goals are exempt).

## Acceptance

- `python3 scripts/run-unit-tests.py --filter LightingMetalTests --scratch-path .build`
  passes, including the new `testKernelMatchesCPUWaterFrame`; the existing cave,
  lava and fixture parity tests and golden digests pass unmodified.
- A Release run with `NOIRPX_BENCHMARK=1` of `LightingBenchmarkTests` prints a
  `LIGHTING_BENCH scene=water` line with `glint_surface_texels` >= 120 and both
  new lines with no `-1` fields, and the benchmark's asserts pass.
- The benchmark still skips without `NOIRPX_BENCHMARK=1`.
- PLAN.md reports the water row and the paired ratio with its fast/slow split,
  states which timing mode the samples fell in, and names the dimensions left
  unverified. This holds whatever the measured ratio is: the goal reports, it
  does not gate.
- `git diff --name-only main...HEAD` touches only Tests/, PLAN.md and Goals/.

## Result

Written at delivery.
