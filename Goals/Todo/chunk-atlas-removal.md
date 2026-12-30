---
id: chunk-atlas-removal
title: The chunk atlas that never reaches the screen goes
status: todo
priority: 20
complexity: 5
epic: graphics
depends: [snapshot-publisher]
blocked-by: []
areas: [renderer, rendering, app-host, tests-infra]
runner: claude
---

## Why

`MetalRenderer.draw` builds a picture of the world from `ChunkAtlas`, then
copies layer 1 of the render graph over it. `MaterialPassCPU` draws that layer
from the full snapshot on an opaque background, so it covers every atlas pixel.
The atlas costs time every frame and nothing it holds is ever seen.

It also keeps other code alive: `ChunkAtlasPlanner`, the reset and refresh rules
in the renderer, `SnapshotBundle.incrementalSnapshot`, and tests that check
those rules although they cannot affect the picture.

The project owner settled the decisions below. The picture does not change.

## Scope

### 1. The renderer

- `AppleHost/MetalRenderer.swift` starts its cell picture from the render
  graph's layer 1. The atlas update, `AtlasSyncState`, `AtlasAction`,
  `atlasAction`, `uploadVisibleChunks`, the atlas composite, its background fill
  and the copy of layer 1 go. The meaning of alpha (255 lit, 0 unlit) stays
  documented where the picture is built.
- `gameModel.recordRenderedChunks` keeps feeding the debug panel. It counts the
  visible chunks that the snapshot holds.
- The unused `materialPipeline`, `materialAtlasTexture` and the
  `materialVertex`/`materialFragment` shaders go too.

### 2. The unloaded set

A streamed run paints visible chunks it does not hold with the unloaded fill.
`UnloadedChunkFill.unloadedChunks` and `ScenarioRender.fillUnloadedChunks` get
that set by calling `ChunkAtlasPlanner.plan(...)` with empty atlas arguments. It
becomes a function next to `UnloadedChunkFill` in `Sources/GamePresentation/`:
the visible chunks minus the residency mask, and nothing without a mask. The
planner tests that check this set move with it. What the fill looks like and its
place in the frame stay.

### 3. Deletions

- `AppleHost/ChunkAtlas.swift`, `Sources/GamePresentation/ChunkAtlasPlanner.swift`
  and their `project.pbxproj` entries; `MaterialAtlas.bytesPerRow` if unused.
- `SnapshotBundle.incrementalSnapshot`. `SnapshotPublisher` stops building it,
  because nothing reads it any more.

### 4. Tests

- Delete the tests that check only the atlas: `ChunkAtlasTests`, the
  upload-planning cases of `ChunkAtlasPlannerTests`, and `testAtlasActionRule`
  and `testSandboxTicksReuseTheAtlas` in `MetalRendererTests`. Keep
  `MetalRendererScalingTests`, in a file named for it.
- `testSandboxTicksRefreshChunkPixels` keeps its intent: a sandbox tick that
  changes cells changes the drawn picture.
- Other tests read `atlasSyncForTesting` to learn which bundle was drawn. They
  check the drawn pixels, or something the program itself keeps. No property is
  added only for tests.
- Tests that read `incrementalSnapshot` from a bundle
  (`PlayerStatusFlagsProductionTests`, `LevelCompleteTransitionTests`,
  `PublishedBundleRetentionTests`, `MetalRendererTests`, `StreamedRunHostTests`,
  `WitchMetalTests`) lose that part, or read it from the run if it checks the
  simulation.

### 5. Docs

Bring up to date: PLAN.md (every place that describes the chunk atlas,
"atlas uploads are live" in M3, and that the dirty-chunk gates guard a core API
the app does not use), README if it names the atlas, `docs/interfaces/host-and-input.md`, `world-streaming.md` and
`snapshots-digest.md`.

### Non-goals

- Reusing the pixels of unchanged chunks (`material-chunk-pixel-cache`, then
  `renderer-atlas-effective-incremental`).
- Moving the drawing order out of the renderer (`render-graph-composed-frame`).
- `SimulationCore`: its `incrementalSnapshot` stays for benchmarks and core
  tests.

## Acceptance

- [ ] `grep -rnE 'ChunkAtlas|[aA]tlasSync|atlasAction|materialPipeline|materialAtlasTexture|materialVertex|materialFragment|incrementalSnapshot' AppleHost Sources/GamePresentation Sources/CaptureComparison Noirpx.xcodeproj`
      returns nothing, and in `AppleHostTests` only reads of a run's own
      `incrementalSnapshot` remain.
- [ ] The picture is the same: headless captures of a Cave Run, a streamed run
      with unloaded chunks in view and a sandbox scenario, at the same ticks, are
      byte-identical before and after.
- [ ] The moved tests for the unloaded set pass with their assertions unchanged,
      and a hosted test shows the fill on a visible chunk outside the residency
      mask and material pixels on a resident one.
- [ ] The debug panel shows the same chunk count as before for a Cave Run
      standing still.
- [ ] `rasterizeP50` from the in-app diagnostics, measured before and after in a
      Release build on the same scene, is not higher after. PLAN.md Baselines
      records both as local Mac numbers.
- [ ] `## Result` lists every deleted test with its reason; no other assertion is
      weakened.
- [ ] Digest pins and `Tests/ScenarioFingerprints/` are unchanged.
- [ ] `scripts/checks.sh <worktree> --quick` and `--full` pass; the macOS and iOS
      builds succeed with no new warning.
- [ ] Pure refactor: no showcase scenario.

## Result

Written at delivery.
