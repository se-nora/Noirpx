---
id: renderer-atlas-effective-incremental
title: The app renders materials from the chunk pixel cache and the dead atlas goes
status: todo
priority: 35
complexity: 6
track: perf
depends: [snapshot-incremental-5-renderer-atlas, render-material-color-exhaustive, material-chunk-pixel-cache, snapshot-publisher]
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

PLAN.md pillar 7 (scale and performance) and M3: render cost should follow
what changed on screen. In the Apple host it does not:

- The chunk atlas never reaches the screen. `MetalRenderer.draw` builds a base
  from the atlas, then copies every opaque pixel of render-graph layer 1 over
  it. `MaterialPassCPU` rasterizes that layer from the full snapshot on an
  opaque background, so the atlas only adds cost.
- If the atlas did reach the screen it would be stale. The double buffer keeps
  only the newest bundle, so the dirty and removed sets of skipped ticks are
  lost. A clean chunk that scrolls into view has no entry. Loading a save with
  the same seed and level at a later tick does not resync.
- The shimmer re-upload scans every live chunk in the world each frame,
  including off-screen ones and frames where the shimmer phase did not change.

`material-chunk-pixel-cache` provides a material base that is proven equal to
the full rasterization. This goal makes the app use it and removes the atlas.
The change is a frame-cost change. The picture on screen must not change.

## Scope

- `AppleHost/MetalRenderer.swift` becomes a thin caller of the cache: one
  cache instance owned by the renderer, reconciled per drawn frame, its image
  the material base of the render graph. The atlas sync (`AtlasSyncState`,
  `atlasAction`), the atlas base composite and the opaque layer-1 copy over it
  go.
- Streamed runs keep their unloaded fill. Today the unloaded set comes from
  `ChunkAtlasPlanner.plan(...)` called with empty atlas arguments. The set
  (visible chunk positions minus the residency mask) is computed by a function
  next to `UnloadedChunkFill` in `Sources/GamePresentation/`; the planner
  tests that pin this set move with it. `UnloadedChunkFill.apply` and its
  place in the frame (after the material base, before the overlay layers) stay.
- Delete, in the same change: `AppleHost/ChunkAtlas.swift`,
  `Sources/GamePresentation/ChunkAtlasPlanner.swift` and the planner tests
  that concern atlas upload planning, the atlas tests in
  `AppleHostTests/ChunkAtlasTests.swift` (keep `MetalRendererScalingTests`, in
  a file named for it), the atlas cases of `MetalRendererTests`
  (`testAtlasActionRule`, `testSandboxTicksReuseTheAtlas`) replaced by cache
  equivalents, the unused `materialPipeline`, `materialAtlasTexture` and
  `materialVertex`/`materialFragment` shaders in `MetalRenderer.swift`,
  `MaterialAtlas.bytesPerRow` if still unused, and the matching
  `project.pbxproj` entries.
- Stop building and publishing `SnapshotBundle.incrementalSnapshot`, which
  then has no consumer. `SnapshotPublisher` builds it. The dirty and removed
  sets need no drain: `Simulation.advance` clears them at the start of every
  tick. `StreamedRunHostTests` follows.
- PLAN.md (M3 "atlas uploads are live", Rendering, and that the
  dirty-precision gates guard a core API the app does not consume) and README
  describe the cache as the app's material path.

Non-goals: the cache itself and the `SimBenchmark` proxy
(`material-chunk-pixel-cache`), lighting and the opacity mask, per-frame
texture allocation (`renderer-frame-resource-ring`), sampling chunk textures
on the GPU, any `SimulationCore` change (the `incrementalSnapshot` API stays
for tests and the benchmark), digests, saves, the level transition, iPhone
measurements.

## Acceptance

- `AppleHostTests/MetalRendererTests`: a sandbox frame held at one tick
  rasterizes 0 chunks on the second draw; a sandbox tick that changes cells
  refreshes those chunk pixels (the intent of
  `testSandboxTicksRefreshChunkPixels` is kept); a lit frame draws without
  errors.
- If `metal-flash-pixel-parity` has merged, its cases pass unmodified.
- Unloaded fill: the moved unit tests pass, and a streamed-run host test shows
  the fill colour on a visible chunk outside the residency mask and material
  pixels on a resident one.
- `grep -rn "ChunkAtlas\|materialPipeline\|materialAtlasTexture\|incrementalSnapshot" AppleHost AppleHostTests Sources/GamePresentation Noirpx.xcodeproj`
  returns nothing. (`UnloadedChunkFill` and the unloaded-set function do not
  match the pattern.)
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
