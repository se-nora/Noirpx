---
id: renderer-atlas-effective-incremental
title: The app renders materials from the chunk pixel cache
status: todo
priority: 35
complexity: 4
epic: performance
depends: [snapshot-incremental-5-renderer-atlas, render-material-color-exhaustive, material-chunk-pixel-cache, render-graph-composed-frame]
blocked-by: []
areas: [renderer, rendering, app-host, tests-infra]
group: renderer-atlas-effective-incremental
runner: claude
refinement-costs: 5.93
refinement-costs-architect: 3.86
refinement-costs-general-purpose: 0.63
refinement-costs-manager: 1.06
refinement-costs-po: 0.38
---

## Why

PLAN.md pillar 7 (scale and performance) and M3: render cost should follow what
changed on screen. In the app it does not: every frame draws every visible
material cell again from the full snapshot, even when nothing changed.

`material-chunk-pixel-cache` provides a material picture that is proven equal to
the full drawing and redraws only the chunks that changed.
`chunk-atlas-removal` has removed the old atlas, and
`render-graph-composed-frame` has put the drawing order behind one call. This
goal makes the app use the cache. The picture on screen must not change.

## Scope

- The renderer (`AppleHost/MetalRenderer.swift`) owns one cache instance for its
  whole life. It is brought up to date once per drawn frame, and its image is the
  material part of the composed frame that `RenderGraph` returns.
- The cache compares chunk content, so no reset rule is needed for a restart, a
  level change, a loaded save, a sandbox restart or skipped ticks.
- The unloaded fill stays where it is: after the materials, before everything
  drawn over them.
- PLAN.md (M3, Rendering) and README describe the cache as the app's material
  path.

Non-goals: the cache itself and the `SimBenchmark` proxy
(`material-chunk-pixel-cache`), lighting and the opacity mask, per-frame
texture allocation (`renderer-frame-resource-ring`), sampling chunk textures
on the GPU, any `SimulationCore` change, digests, saves, the level transition,
iPhone measurements.

## Acceptance

- `AppleHostTests/MetalRendererTests`: a sandbox frame held at one tick
  rasterizes 0 chunks on the second draw; a sandbox tick that changes cells
  refreshes those chunk pixels; a restart and a level change show the new world
  on the first frame; a lit frame draws without errors.
- The picture is the same: headless captures of a Cave Run, a streamed run with
  unloaded chunks in view and a sandbox scenario, at the same ticks, are
  byte-identical before and after.
- The hosted tests for flash parity and for the unloaded fill pass unmodified.
- `scripts/checks.sh <worktree> --quick` and `--full` pass, and
  `xcodebuild test -project Noirpx.xcodeproj -scheme Noirpx -destination 'platform=macOS,arch=arm64' -only-testing:AppleHostTests`
  passes (a failure that also happens on unchanged `main` is recorded, not
  hidden).
- A macOS Release build shows the cave correctly after moving, digging and a
  restart, and a streamed run shows the unloaded fill at the residency edge
  (screenshots; no seams at chunk edges). A load of a save is checked in the
  app only if the UI offers it, otherwise reported NOT VERIFIED in the app.
- The in-app diagnostics rasterize p50 (`GameModel` `rasterizeP50`) is
  recorded before and after in a Release build on the same scene and is not
  higher after; PLAN.md Baselines records both as local Mac numbers.
- Nothing on screen changes, so no showcase scenario.

## Result

Written at delivery.
