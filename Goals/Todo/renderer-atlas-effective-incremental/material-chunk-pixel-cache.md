---
id: material-chunk-pixel-cache
title: A cache of visible chunk pixels that equals the full material rasterization
status: todo
priority: 34
complexity: 7
track: perf
depends: [snapshot-incremental-5-renderer-atlas, render-material-color-exhaustive]
blocked-by: []
areas: [rendering, tests-infra]
group: renderer-atlas-effective-incremental
runner: claude
---

## Why

PLAN.md pillar 7 (scale and performance) and M3: render cost should follow
what changed on screen. `MaterialPassCPU` rasterizes the whole viewport from
the full snapshot every frame, and the chunk atlas in the Apple host, which
was meant to avoid that, never reaches the screen
(`renderer-atlas-effective-incremental`). The missing piece is a material base
that reuses the pixels of chunks whose content did not change and that is
provably the same picture.

This goal builds and proves that piece in `GamePresentation`, where it is
testable without Metal. The host adopts it in the parent goal.

## Scope

- A pixel cache in `Sources/GamePresentation/` that each frame reconciles the
  visible chunk range against the immutable snapshot. It is keyed on chunk
  content (cells and burning state) and on the shimmer phase, not on ticks or
  `IncrementalSnapshot`, so skipped ticks, a world swap and a chunk that
  scrolls into view cannot leave it stale.
  - Rasterize a visible chunk only when it has no entry, its content differs,
    or it shimmers and the phase flipped.
  - When the snapshot has no such chunk, show background and drop the entry.
  - Evict entries outside the visible range.
  - One integer origin serves both the visible chunk range and the
    projection.
- The cached image is the material base of the render graph.
  `MaterialPassCPU` is split into the material base and the character and
  hazard-mark overlay. Callers that do not pass a cache get the same pixels as
  today; the headless render path keeps its behaviour.
- The `SimBenchmark --incremental` draw proxy
  (`Sources/SimBenchmark/IncrementalBenchmark.swift`) measures reconcile plus
  compose of this cache, and the README text for the proxy says so.
- A reproducible Release command prints P50/P95 for the full material
  rasterization and for reconcile plus compose on the same Cave Run frames.

Non-goals: any file under `AppleHost/` (the parent goal wires the renderer and
deletes the atlas), lighting and the opacity mask, GPU chunk textures, any
`SimulationCore` change, digests, saves.

## Acceptance

Headless tests, run by `scripts/checks.sh <worktree> --quick`. The default
tier holds focused cases of under 3 s each; long multi-seed pan and
skipped-tick sweeps go in the `NOIRPX_SLOW_TESTS` tier.

- The composed base equals the full material rasterization byte for byte on a
  Cave Run world (seed 42, 120 ticks, 509 x 286 viewport), reconciling every
  tick, and also when reconciling every third tick with one 17-tick gap.
- The same equality holds after panning at least three chunks on each axis,
  including negative chunk coordinates, with a camera position that differs
  from `viewport.center`; after a chunk is removed; and after the world is
  swapped for a different one at the same positions (restart, or a load at a
  later tick).
- Igniting and quenching pitch or oil without a material change updates the
  pixels.
- Render-graph layer 1 with the cached base equals layer 1 without it,
  including the character standing in burning pitch or oil (hazard marks).
- Work count: a second reconcile of the same static, non-shimmering view
  rasterizes 0 chunks; a pan with no content change rasterizes only the newly
  visible chunks; a static water chunk over ticks 0-8 is rasterized again only
  at phase flips.
- Resident entries never exceed the number of chunk positions in the visible
  range, also after panning across the map.
- Timing, with no wall-clock test gate: the command above is in the README and
  its output is in `## Result`. The cache P50 is not higher than the full
  rasterization beyond run-to-run noise; otherwise the goal is not accepted
  and `## Result` records why. PLAN.md Baselines records both as local Mac
  numbers.
- Existing render tests and golden digests pass unmodified; nothing on screen
  changes, so no showcase scenario.

## Result

Written at delivery.
