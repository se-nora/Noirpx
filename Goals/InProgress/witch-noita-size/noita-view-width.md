---
id: noita-view-width
title: Show 427 cells across the screen instead of 509
status: inprogress
priority: 8
complexity: 5
epic: graphics
depends: []
blocked-by: []
areas: [rendering, renderer, app-host, streaming]
group: witch-noita-size
runner: claude
---

## Why

PLAN.md pillar 6. Noita's default view is 427 x 242 cells; ours is 509 cells along the long edge, so everything is
drawn about 1.2x smaller. The project owner earlier asked to keep the zoomed-out view
(`fix-input-cell-scale-mismatch`, 0.139.0) and has now chosen Noita's size. Measurements: `witch-noita-size`.

## Scope

- `FixtureViewport.longEdgeCells` 509 becomes 427, in Cave Run, Streamed Run and the sandbox.
- The same number is written out elsewhere: `StreamedRun.viewEdgeCells`, `CameraController.swift`,
  `SandboxValidation.longEdgeRange`, the two streamed scenarios with `cameraLongEdgeCells: 509`, and
  `SimBenchmark`'s streaming cameras. Derive them from one constant where the module boundary allows
  (`SimulationCore` must not import presentation code); where it does not, a test pins them equal.
- Check what depends on the visible area: pointer to cell mapping, camera clamping at world edges, streamed residency
  and pre-generation around the focus, light tile limits, spatial audio range, and touch aiming.
- Correct "World scale: Noita versus Noirpx" in `PLAN.md`: one Noita screen is 427 x 242 cells, not 320 x 180, so the
  base map is about 84 screens wide and 102 tall. Update the current-state 509 figures in `PLAN.md`, `README.md` and
  `docs/interfaces/`. Dated benchmark results keep theirs.
- Out of scope: a zoom setting, zoom effects (`camera-zoom-effects`), HUD size, her body.

## Acceptance

- A 1920 x 1080 drawable shows 427 x 240 or 241 cells at about 4.5 pixels per cell.
- `git grep -nw 509` finds only dated measurements, history and unrelated numbers; `## Result` lists what is left.
- Pointer tests pass at the new scale: painting and aiming hit the cell under the pointer at the centre and all four
  corners.
- The streamed run shows no unloaded chunk while falling at full speed in the existing priority benchmark.
- Frame time at 1920 x 1080 is no worse than before in the existing render benchmark.
- Captures of Cave Run, Streamed Run and the sandbox, before and after with the same seed, were looked at.
- Changed fingerprints are recorded as intended.
- One of the streamed scenarios at the new default width is the showcase; its MP4 path is part of the QA evidence.

## Result
