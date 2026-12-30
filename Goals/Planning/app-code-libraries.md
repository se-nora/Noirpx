---
id: app-code-libraries
title: Plan moving the audio and simulation-worker code out of the app target into libraries
status: planning
priority: 50
complexity: 7
epic: engine
depends: []
blocked-by: []
areas: [audio, simulation-worker, app-host, tests-infra]
runner: claude
---

## Why

The project owner asked for this split to be planned (2026-12-30).

The simulation, presentation, saving and input code are libraries with ordinary package tests. The rest, about 43 files
in `AppleHost/`, is one app target: audio, the simulation worker, Metal, the game model and the windows. Its tests must
run inside the app, one at a time. Libraries would give audio and the worker a boundary the compiler checks, and let
their tests run beside the other package tests.

The gain is mainly structure, not speed. Seconds are the "after" column of
`docs/test-suite-audit/hosted-tests.tsv` (one loaded run). Tests are grouped by the app types their file names, so the
counts are upper bounds for what can move:

| Hosted tests that need | Tests | Seconds |
|---|---|---|
| only audio code | 375 | 38 |
| the simulation worker (some also audio) | 123 | 132 |
| other app code | 654 | 850 |

For speed, `starting-run-cache-hosted` is the larger lever (1343 s to 667 s in its prototype) and does not need this.

## Scope

This is a plan to refine, not yet an implementation order.

1. **Audio library first**, about 4,400 lines: the `Audio*`, `Music*`, `Sound*`, `Spatial*` and `Vocal*` files. Found
   by a search for type names, to be confirmed by a build:
   - It needs two types from the rest of the app: `SnapshotBundle` (in `MusicDirector`, `MusicMomentDetector`) and
     `AppScreen` (declared in `GameModel.swift`, used in `MusicDirector`).
   - `AudioEngine.swift` uses AppKit's active and inactive notifications.
   - Decide where the sound files are loaded from: they are in the app bundle today.
2. **Simulation worker as a possible second library**, about 2,650 lines: `SimulationWorker`, `SnapshotBundle`,
   `InputSlot`, `DoubleBuffer`, `WorkerTimingLog`. It needs two types declared in `AudioEngine.swift`:
   `AudioOcclusionWorldSink` and `SnapshotWorldProvider`. Audio needs `SnapshotBundle` in turn, so the shared types
   need a home both can use, or the two libraries would depend on each other.

Refinement decides:
- Whether the worker follows, or audio alone is enough.
- Which tests really run without the app. Some may need a real app, a run loop or a sound device; those stay hosted.
- What becomes public, and whether the real-time audio path loses speed across the module boundary (measure it).
- The order of landings, each one merging on its own, and the PLAN.md entry for the new boundary.

Out of scope: moving the game model, Metal or the windows, and any change to how the game sounds or behaves.

## Acceptance

- [ ] The goal is refined into small goals, or dropped with the reason, with each dependency above confirmed by a build.
- [ ] Each resulting goal says which tests move, which stay hosted and why.
- [ ] Expected test time is stated from a measurement, not from the upper bounds above.
