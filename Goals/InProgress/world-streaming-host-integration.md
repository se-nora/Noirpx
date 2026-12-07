---
id: world-streaming-host-integration
title: Play the streamed world in the app
status: inprogress
priority: 22
complexity: 8
track: noita
depends: [world-streaming]
blocked-by: []
areas: [sim-engine, host, simulation-worker]
runner: claude
---

## Why
`StreamedWorld` streams a 16,384 × 32,768-cell world in `SimulationCore` and is
measured headless (`SimBenchmark --streaming`), but the app still runs the
fully materialized Cave Run, so nobody can walk the big world yet (PLAN.md,
world scale). This goal puts the character in the streamed world and the
camera on its focus, the step before `world-continuous-descent`.

## Scope
- A `StreamedRun` session in `SimulationCore` owns a `StreamedWorld` and the
  `FixtureCharacter`: spawn on the spawn pad at the top, character physics
  against resident chunks, painting and casting through `StreamedWorld`'s
  writers, and `advance(focus:)` with the camera focus every tick.
- `SimulationWorker` runs a `StreamedRun` behind a title-screen entry or a
  setting; Cave Run stays the default until Nora chooses otherwise.
- `SnapshotBundle` carries a residency mask so the renderer can tell "not
  loaded" from "empty"; the renderer atlas evicts chunks on the snapshot's
  removed set.
- Camera bounds become `StreamedWorld.worldCells`; `recenter(on:)` runs
  behind the loading screen.
- Out of scope: saving a streamed run (`world-streaming-modified-chunk-persistence`),
  background generation (`world-streaming-parallel-generation`), biome
  content (`world-streaming-biome-content`), creatures in the streamed world.

## Acceptance
- From the app, a streamed run starts at the spawn pad, and the character can
  walk the guide corridor down several generation chunks and along a gallery
  without a visible unloaded hole at the declared camera speed.
- The renderer never draws a chunk the snapshot does not hold; evicted chunks
  disappear from the atlas the tick they are removed (tested on the
  `SnapshotBundle` and atlas paths).
- Painting and casting in the streamed world modify only resident chunks and
  survive walking away and back (store round trip through the session).
- A deterministic replay of the same seed and inputs through `StreamedRun`
  produces the same final digest twice.
- A showcase scenario or capture of the streamed run, a macOS Release visual
  check with screenshots, and the default tests, `checks.sh --quick` and the
  replay gate green.

## Result
Delivered: an opt-in `StreamedRun` session in `SimulationCore` (spawn pad /
`corridor:<depth>` / `gallery:<band>` starts, focus = camera centre clamped for a
509-cell view, transactional `advance`, resident-only paint and cast, one new
replay golden `0x9cf2cc7aa49291f1`), `SnapshotBundle.residentChunks` (nil for
Cave Run), `ChunkAtlasPlanner`/`ChunkAtlas` eviction on removed or
absent-from-mask chunks and an `UnloadedChunkFill` for visible non-resident
chunks, the `SimulationWorker` streamed path behind the launch argument /
defaults key `noirpx.settings.debug.streamedRun` (`spawn`, `corridor:<n>`,
`gallery:<n>`; Cave Run stays the default), a visible-only palette discovery scan
and no world map in streamed mode, docs (`docs/interfaces/world-streaming.md`,
`host-and-input.md`, `INTERFACES.md`, `PLAN.md`, `README.md`) and five follow-up
Planning goals (title entry, HUD/map, vitals, priority residency, creatures).
Checks: `scripts/checks.sh --quick` exit 0 (1876 xctest passed/36 skipped, 31
swift-testing passed, iOS Simulator build), replay gate cross-check 5 OK, macOS
Release build OK, reviewer APPROVE (code and focused re-review). No core
file (`Simulation`, `StreamedWorld`, generator, `CaveRun`, `FixtureCharacter`,
`FixtureViewport`, `ViewportTracker`) was changed.

Unverified dimensions (environment, not defects):
- The AppleHost tests (`StreamedRunHostTests`, `ChunkAtlasTests` additions,
  `SettingsStoreTests` addition) compile (`TEST BUILD SUCCEEDED`) but were never
  executed: `xcodebuild test` ended with "test runner hung before establishing
  connection" twice. So the host half of the mask criterion and the worker /
  GameModel criterion (A9) rest on code review only.
- The macOS Release visual check is recorded UNVERIFIED with 0 captures: the
  Release app launched by PID never exposed a window to `screenctl`. No
  screenshot of the spawn pad, the corridor, the gallery or the default Cave
  Run exists, and no tick/publish telemetry or `frameWorkUs` was captured. The
  on-screen unloaded fill, "no visible hole" at the declared camera speed (the
  core and viewport tests prove residency of the visible window, assuming the
  modelled camera lag of up to 16 cells) and the visible-only scan cost are
  untested in a running app. To verify by hand: launch Release with
  `-noirpx.settings.debug.streamedRun spawn` (or `corridor:2048`, `gallery:0`).
- `scripts/checks.sh --full` did not complete: at the delivery gate (merged
  with `main` incl. save-slots-ui-title) the Release `MetalRendererTests` step
  ended "The test runner hung before establishing connection" with no host test
  executed (the app cannot reach window-server services in the unattended
  session; the same hang as save-slots-ui-title and run-load-transition). All
  other full-tier steps passed on the merged tree (xctest 1903 passed / 36
  skipped, swift-testing 31 passed, macOS Debug build succeeded; a first gate
  attempt failed only on a stale `DerivedData/mac-release` built before the
  merge and passed the build after `xcodebuild clean build`). Delivered on the
  green quick tier per the 2026-11-24 owner direction.
- The follow-up goal `world-streaming-host-verification` (Planning) runs the
  host tests and takes the screenshots once an environment allows; the title
  entry depends on it.
- Showcase scenario: none fits. `SandboxScenario` is an authored fixed-size
  `CaveRun` world and `SandboxRunner`/`CaptureComparison` cannot host a
  `StreamedWorld`; the screenshots above are the visual artifact once a session
  can capture them.
- Replay claim is the same seed, start, inputs and install budget only; the
  golden changes with any generator, radius, install-cap, digest or character
  physics change. The streamed gallery tests are seed-fragile (seed
  `0x5717EA3D00000016`).
- Known limits recorded in the docs: save is refused in streamed mode, a
  transient unloaded hole at chunk distance 5 is possible while the backlog
  drains, `ownerBodyCells` is empty so projectile friendly-fire gating differs
  from Cave Run.
