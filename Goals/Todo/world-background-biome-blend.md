---
id: world-background-biome-blend
title: Blend biome backgrounds across streamed band boundaries and show them behind fire and steam
status: todo
priority: 29
complexity: 5
epic: graphics
depends: [world-background-rendering]
blocked-by: []
areas: [rendering]
runner: claude
---

## Why

The streamed run's biome backgrounds meet at hard band edges: one column
switches from one style to the next on a single row, which reads as a seam
rather than one cave passing into another. Fire and steam cells still paint
over the background with their own opaque colour, so a burning room hides
the biome behind the flames.

## Scope

- `BackgroundBiomeColumns` (and `BackgroundPattern.fill`, which reads it)
  mixes the two styles over a band of about 8 to 16 cells across each
  streamed band boundary, per column, so the transition follows the
  boundary's wobble. Integer math, deterministic, world-locked as today.
- Fire and steam cells show the background through their colour (a blend
  of the material colour over the background), on the CPU paths and the
  Metal base seed alike.
- Out of scope: Cave Run levels (one biome per level), the sky and surface
  layers, the background's motif and colour table.

## Acceptance

- A test walks the cells of one column across a boundary and shows the mix
  toward the deeper style is monotonic over the blend band, with pure
  styles outside it.
- The world lock holds: shifting the viewport by D cells shifts the
  background pixels by D, across the blend band, on every render path.
- Fire and steam cells over a background differ by background style; other
  materials stay unchanged.
- `rasterizeChunk`, the CPU material pass and the `.columns` build cost at
  most 10% more than before (`BackgroundPatternBenchmarkTests` with
  `NOIRPX_BENCHMARK=1`), and `SimBenchmark --incremental`'s renderer proxy
  does not regress beyond its run-to-run spread.
- A visual check of the blend in the headless streamed run, and a showcase
  scenario (or an update of `streamed-lit-background`) whose capture shows
  the blended boundary and a fire over the background.

## Result
