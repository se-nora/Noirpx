---
id: emissive-light-merging-spike
title: Measure what merging emitter cells into fewer lights saves and how it changes the image
status: inprogress
priority: 34
complexity: 5
track: perf
depends: [lighting-tile-light-culling]
blocked-by: []
areas: [rendering]
group: emissive-light-merging
runner: claude
---

## Why

Each emitting cell is its own light (`FixturePixels.emissiveLight`: lava
intensity 0.05 radius 6, fire 0.08 radius 8). In the dense lava scene of
PLAN.md "Lighting pass baseline" that is 2,897 lights, and the shipping GPU
kernel takes 13.96 ms p50 there against the 8.3 ms lighting target. The exact
levers are spent: tile lists are shipped and `lighting-lava-ray-cost` measured
that early exit and a shared attenuation tile do not close the gap. Merging
connected emitter cells into fewer lights is the next lever, but it is lossy:
it changes the light map, and the project owner decides which change is
acceptable. That decision needs numbers and pictures, which do not exist yet.

This spike produces them. It ships no behaviour change.

## Scope

- A light-list reduction step that runs between emitter collection and the
  lighting pass, implemented behind a parameter that only tests and the
  benchmark set. The shipping render path keeps one light per emitting cell
  and stays byte-identical.
- At least two merge variants, deterministic (a function of the visible cells
  only: no frame index, no random numbers, stable iteration order), for
  example:
  - fixed blocks: emitters of one kind inside an aligned k × k cell block
    become one light at their centroid, intensity summed, radius widened by
    the block extent (k = 2 and k = 4);
  - rim only, interior dark (`rim-dark`): emitters whose four neighbours are
    all the same emitter kind are dropped, the boundary cells keep their
    lights, and nothing else changes. Interior cells of a pool show only the
    light that reaches them from the rim, so a pool thicker than twice the
    light radius darkens in the middle (no x-ray into the pool). This is the
    owner's explicit "no brightening" reference;
  - rim only, interior self-lit (`rim-floor`): the same reduction, plus a
    self-light floor for emitter cells so the interior stays bright without
    emitting. The floor is applied in the composite through a parameter that
    only tests and the benchmark set (the 0.5 floor of the owner decision in
    `emissive-self-light-readability`, for the same materials), so the
    shipping composite stays untouched. The floor is a property of the cell,
    not of the light list.
  Optionally report each rim variant also with the rim intensity scaled to
  compensate the outward glow the dropped interior lights contributed
  (a single named factor, measured, not tuned by eye).
  Further variants are welcome if they are cheap to add.
- Measurements with the existing harness
  (`NOIRPX_BENCHMARK=1 swift test -c release --filter LightingBenchmarkTests`),
  in one session on one machine, shipping list and each variant interleaved,
  for the cave scene and the lava scene of the baseline:
  - light count, tile-list build time, GPU kernel p50 and maximum, CPU pass
    median;
  - light-map difference against the shipping list: maximum and mean absolute
    difference per channel over all texels, and the share of texels that
    differ by more than 2/255 and by more than 8/255;
  - cost of the merge step itself per frame.
- Pictures: for the lava scene and for one small case (a one-cell lava stream
  and a lone fire cell next to rock), the lit frame with the shipping list and
  with each variant, plus an amplified difference image; for `rim-dark` and
  `rim-floor` also a pool wider than twice the light radius (for example 30 x
  12), where the interior difference between the two is visible, written under
  `.goal/` with absolute paths in `## Result`.
- PLAN.md "Lighting pass baseline" gains the table of these results and one
  paragraph naming the variant recommended for `emissive-light-merging`, or
  stating that no variant reaches 8.3 ms.

Non-goals: enabling any merge in the app or in `CaptureComparison`, changing
emitter intensity or radius, the light-map resolution, the Metal kernel,
enabling the self-light floor in the shipping composite
(`emissive-self-light-readability` owns it; the spike only applies it behind
the test parameter for `rim-floor`), explaining the cave
timing bimodality (`lighting-cave-gpu-timing-bimodality`).

## Acceptance

- `swift test` passes with existing lighting golden digests
  (`LightingMetalTests.testGoldenDigestCPU` and the parity tests) unmodified:
  the shipping path is unchanged.
- Unit tests for each variant: the merged list is identical for two calls on
  the same cells; a scene without emitters yields an empty list; an isolated
  emitter cell is kept as it is; total emitted intensity per emitter kind is
  preserved by the block variant; `rim-dark` and `rim-floor` keep identical
  light lists and a 3 x 3 pool yields exactly the 8 rim lights; `rim-floor`
  raises only emitter cells to the floor and leaves every other texel
  identical to `rim-dark`.
- PLAN.md contains the results table for both scenes with every metric listed
  in Scope, measured in one session, and the lava GPU p50 of the shipping list
  measured in that session next to the recorded 13.96 ms.
- `## Result` lists the absolute paths of the comparison pictures and states,
  per variant, whether lava GPU p50 is at or below 8.3 ms.
- `## Result` ends with the question for the project owner in the form the
  parent goal needs: which variant, if any, is visually acceptable.
- No visible change: no showcase scenario. `scripts/checks.sh --full` passes.

## Result

Written at delivery.
