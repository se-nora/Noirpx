---
id: streamed-band-pocket-density
title: Make each streamed band's pockets visible at its gallery start
status: inprogress
priority: 25
complexity: 6
track: noita
depends: [streamed-lava-dwell-growth, streamed-pocket-tick-cost]
blocked-by: []
areas: [worldgen, streaming]
runner: claude
---

## Why

The streamed world stacks the eight `CaveBiomeRoster` biomes, but the pockets
are so sparse that no gallery-start capture shows a band's materials, so only
the HUD name tells the bands apart. PLAN.md pillar 4 (descent and run
structure) wants distinct biomes on a vertical descent. Non-acting materials
(ice, gold) cost no acting-cell budget. Acting liquids can grow only as far as
their charged factor allows: the lava bands (1 and 6, charged 9) hold at most 21
generated acting cells per 9 x 9-chunk region (192 / 9). This goal follows
`streamed-lava-dwell-growth`, which sets the final charged factors the density
has to fit.

## Scope

- `Sources/SimulationCore/World/StreamedWorldGenerator.swift`: raise the
  per-band pocket thresholds (`pocketAbove`, line 70) and pocket size until each
  band's palette is visible near its gallery. Integer only, position keyed, no
  new materials, no change to `CaveBiomeRoster` or Cave Run.
- Re-measure with `SimBenchmark --streaming` and keep
  `StreamedWorldContentBudgetTests` charging at or above the printed factors.
- Regenerate the streamed goldens and affected scenario fingerprints.
- `Sources/SandboxScenarios/Scenarios/StreamedBandBoundary.swift`: its summary
  and `durationRationale` say exactly what
  `Tests/SandboxScenariosTests/StreamedBandBoundaryTests.swift` asserts
  (`crossingTick` and `bothBiomesShownTick`); both tick values move if the
  pockets move.
- Non-goals: the budget or its reaction factors beyond what the benchmark
  prints, material rules, Cave Run, the creature roster.

## Acceptance

- A generator-level test counts, for every band, the pocket-material cells
  (`StreamedWorldGenerator.pocketMaterials(band:)`) in the 509 x 318-cell view
  centred on the `StreamedRun.Start.gallery(band:)` character position (the
  `--streaming --screenshots` view), over at least 4 seeds, and asserts at
  least `min(64, floor(96 / charged factor))` per band and seed. Bands whose
  requirement is below 64 are named in the Result with their charged factor
  and the generated-peak times factor arithmetic.
- `StreamedWorldContentBudgetTests` passes in release with every charged factor
  at or above the factor the final `--streaming` run prints; `--streaming` and
  `--streaming-priority` pass.
- Manual check: the eight `SimBenchmark --streaming --screenshots` PNGs are
  opened and each is described as showing at least one visible pocket of its
  band's palette.
- `scripts/replay-gate.sh` and `scripts/phased-replay-gate.sh` pass; only
  streamed goldens and streamed fingerprints change, and the Result lists them.
- The `streamed-band-boundary` summary and rationale match its test's
  assertions.

## Result

Written at delivery.
