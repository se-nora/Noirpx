---
id: renderer-atlas-effective-incremental
title: Render materials from a cache of visible chunk pixels
status: planning
priority: 35
track: perf
depends: [snapshot-incremental-5-renderer-atlas, render-material-color-exhaustive]
blocked-by: []
areas: [renderer, rendering, app-host, tests-infra]
runner: claude
complexity: 7
---

## Why

PLAN.md pillar 7 (scale and performance) and M3: render cost should follow what
changed on screen. Findings from reading the code (not built, run or measured):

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

The change is a frame-cost change. The picture on screen must not change.

## Scope

Design chosen at refinement (the delivery architect specifies it): a pixel cache
in `Sources/GamePresentation/` that each frame reconciles the visible chunk range
against the immutable snapshot. It is keyed on chunk content (cells and burning
state) and on the shimmer phase, not on ticks or `IncrementalSnapshot`.

- Rasterize a visible chunk only when it has no entry, its content differs, or
  it shimmers and the phase flipped. Show background and drop the entry when the
  snapshot has no such chunk. Evict entries outside the visible range.
- Use one integer origin for both the visible chunk range and the projection.
- The cached image becomes the material base of the render graph.
  `MaterialPassCPU` is split into the material base and the character and
  hazard-mark overlay; the headless render path keeps its behavior.
- `AppleHost/MetalRenderer.swift` becomes a thin caller of the cache.
- Delete, in the same change: `AppleHost/ChunkAtlas.swift`,
  `Sources/GamePresentation/ChunkAtlasPlanner.swift` and its tests, the atlas
  tests in `AppleHostTests/ChunkAtlasTests.swift` (keep
  `MetalRendererScalingTests`), the unused `materialPipeline`,
  `materialAtlasTexture` and `materialVertex`/`materialFragment` shaders in
  `MetalRenderer.swift`, `MaterialAtlas.bytesPerRow` if still unused, and the
  matching `project.pbxproj` entries.
- Stop building and publishing `SnapshotBundle.incrementalSnapshot`, which then
  has no consumer. The worker still drains the dirty and removed sets.
- Point the `SimBenchmark --incremental` draw proxy at the new code path, and
  update the README proxy text and PLAN.md (M3 "atlas uploads are live",
  Rendering, and that the dirty-precision gates guard a core API the app does
  not consume).

Non-goals: lighting and the opacity mask, per-frame texture allocation, sampling
chunk textures on the GPU, any `SimulationCore` change (the `incrementalSnapshot`
API stays for tests and the benchmark), digests, saves, wiring the level
transition, iPhone measurements.

## Acceptance

Headless tests, run by `scripts/checks.sh <worktree> --quick`. The default tier
holds focused cases of under 3 s each; long multi-seed pan and skipped-tick
sweeps go in the `NOIRPX_SLOW_TESTS` tier.

- The composed base equals the full material rasterization byte for byte on a
  Cave Run world (seed 42, 120 ticks, 509 x 286 viewport), reconciling every
  tick, and also when reconciling every third tick with one 17-tick gap.
- The same equality holds after panning at least three chunks on each axis,
  including negative chunk coordinates, with a camera position that differs from
  `viewport.center`; after a chunk is removed; and after the world is swapped for
  a different one at the same positions (restart, or a load at a later tick).
- Igniting and quenching pitch or oil without a material change updates the
  pixels.
- Render-graph layer 1 with the cached base equals layer 1 without it, including
  the character standing in burning pitch or oil (hazard marks).
- Work count: a second reconcile of the same static, non-shimmering view
  rasterizes 0 chunks; a pan with no content change rasterizes only the newly
  visible chunks; a static water chunk over ticks 0-8 is rasterized again only at
  phase flips.
- Resident entries never exceed the number of chunk positions in the visible
  range, also after panning across the map.

App, build and cleanup:

- `scripts/checks.sh <worktree> --quick` and `--full` pass, and
  `xcodebuild test -project Noirpx.xcodeproj -scheme Noirpx -destination
  'platform=macOS,arch=arm64' -only-testing:AppleHostTests` passes (a failure
  that also happens on unchanged `main` is recorded, not hidden).
- A macOS Release build shows the cave correctly after moving, digging and a
  restart (screenshots; no seams at chunk edges). A load of a save is checked in
  the app only if the UI offers it, otherwise reported NOT VERIFIED in the app.
- `grep -rn "ChunkAtlas\|materialPipeline\|materialAtlasTexture\|incrementalSnapshot"
  AppleHost AppleHostTests Sources/GamePresentation Noirpx.xcodeproj` shows no
  remaining use of the deleted code (`MetalRendererScalingTests` may stay in its
  file, renamed to match its content).
- Timing, with no wall-clock test gate: a reproducible command prints P50/P95
  for the full material rasterization and for reconcile plus compose on the same
  Cave Run frames in Release. The new P50 must not be higher than the full
  rasterization beyond run-to-run noise, otherwise the goal is not accepted. The
  in-app diagnostics "Rasterize p50" is recorded before and after in a Release
  build. PLAN.md Baselines records both as local Mac numbers.

## Rewrite before dispatch
It orders deletion of `ChunkAtlasPlanner`, which the streamed unloaded fill still uses (`MetalRenderer.swift`), and its grep acceptance forbids that use. Keep the 17-tick gap acceptance.
Fix this, then remove this section, before moving the goal to Todo.

## Result

Written at delivery.
