---
id: streamed-band-pocket-density
title: Make each streamed band's pockets visible at its gallery start
status: planning
priority: 25
complexity: 6
track: noita
depends: [world-streaming-biome-content]
blocked-by: []
areas: [worldgen, streaming]
runner: claude
---

## Why
The streamed world stacks the eight biomes, but the pockets are so sparse that
no gallery-start capture shows a band's materials, so only the HUD name tells
the bands apart. PLAN.md wants distinct places on a descent. Non-acting
materials (ice, gold) cost no acting-cell budget; liquids can grow only as far
as their charged factor allows (lava bands: at most 21 generated cells per
region at factor 9).

## Scope
Raise the per-band pocket thresholds and pocket size in
`StreamedWorldGenerator` (integer only, position keyed, no new materials, no
change to `CaveBiomeRoster` or Cave Run) until each band's palette is visible
near its gallery. Re-measure factors with `SimBenchmark --streaming`.
Regenerate streamed goldens and affected fingerprints. Update the
`streamed-band-boundary` summary so it says exactly what its test asserts.

## Acceptance
- A test counts, for every band, the band's pocket-material cells in the follow
  camera view at the `gallery:<band>` start (default long edge) and asserts at
  least 64. A band that cannot reach 64 within the content budget is named in
  the Result with its generated-peak times charged-factor arithmetic.
- `StreamedWorldContentBudgetTests` passes in release with every charged factor
  at or above the factor the final `--streaming` run prints; `--streaming` and
  `--streaming-priority` pass.
- Manual check: the eight `SimBenchmark --streaming --screenshots` PNGs are
  opened and each is described as showing at least one visible pocket of its
  band's palette.
- `replay-gate.sh` and `phased-replay-gate.sh` pass; only streamed goldens and
  streamed fingerprints change, and the Result lists them.
- The `streamed-band-boundary` summary text matches its test's assertion.
