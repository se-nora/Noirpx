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
