---
id: audio-occlusion-stub
title: Audio occlusion — material-grid raycast interface
status: inprogress
priority: 28
complexity: 2
track: noita
depends: [audio-occlusion-interface, audio-occlusion-live-wiring]
blocked-by: []
areas: [audio, host, world]
group: audio-engine
---

## Why

Sounds should be attenuated by solid materials between the source and listener. This requires a raycast through the material grid. The full feature is delivered in two vertical slices: (1) the pure interface, DDA math, and `AudioEngine.play()` multiply with a test provider (no behavior change in the app); (2) the worker-thread wiring that connects the live `Simulation` grid so occlusion is audible in the real cave. This umbrella goal tracks both; `audio-engine-foundation` and `audio-deterministic-scheduler` depend on the complete feature.

## Scope

**Sub-goals (delivered in order):**

1. `audio-occlusion-interface` — Protocol `WorldProvider`, pure `occludesAudio`, DDA `occlusionGain`, multiplication in `play()`, unit/integration tests with mock provider. `worldProvider == nil` → gain 1.0 (stub). No behavior change in the running app.

2. `audio-occlusion-live-wiring` — `SimulationWorker` sets/clears `audioEngine.worldProvider = run.simulation` per tick; `Simulation` conforms to `WorldProvider` via extension; integration test through the worker. Turns occlusion on in the real app.

**Out of scope for both slices:**
- Frequency-dependent attenuation
- Non-solid material attenuation (water, lava, sand)
- Diffraction around corners
- Reverb/ambient occlusion
- Optimized raycast (DDA is correct; Bresenham is a future optimization)

## Acceptance

- Both sub-goals merged and passing their acceptance criteria.
- The running app attenuates sounds behind `.solid`, `.sanctuaryWall`, `.crystal`, `.gold` walls (verify manually or via integration test).
- No regression to existing audio tests (pan, distance, volume, ambientBed).

## Non-Goals

- True 3D spatial audio / HRTF / `AVAudioEnvironmentNode`
- Doppler (handled by `audio-spatial-3d-doppler`)
- Listener smoothing (handled by `audio-listener-camera-smooth`)

## Result

Both slices were already on main when this umbrella ran:
`audio-occlusion-interface` (0.288.0: `WorldProvider`, `occludesAudio`, DDA
`occlusionGain`, the multiply in `play()`) and `audio-occlusion-live-wiring`
(0.383.0: `SnapshotWorldProvider` installed by the simulation worker per pump).
This pass added the missing proof for the umbrella's second acceptance line:
only `.solid` had been driven through the live worker path. `blastScenario`
in `AppleHostTests/AudioOcclusionLiveWiringTests.swift` now takes a
`wallMaterial` (default `.solid`) and paints a `.solid` support row under the
wall, because gold and ice fall into the cleared cave air otherwise; it asserts
each wall cell survives to the tick the sound is queued. A new test drives an
explosion behind two wall cells of each of `.solid`, `.sanctuaryWall`,
`.crystal` and `.gold` through the worker and engine and checks the queued
volume is the clear-line volume times 0.25. A control with `.ice` (not
occluding) checks the volume is unattenuated. Removing `.gold` from
`occludesAudio` makes the new test fail ("0.5 is not equal to 0.125"). No
production code changed.

Checks: the focused run of `AudioEngineOcclusionTests` and
`AudioOcclusionLiveWiringTests` passed (32 tests, 0 failures);
`scripts/checks.sh --quick` with the warning gate passed (3662 package tests
passed, 47 skipped; no new warnings). `--quick` only builds `AppleHostTests`:
the existing pan, distance, volume and ambientBed suites were built but not
executed in this pass, and are unmodified (no production code or other test
body changed). The delivery `--checks full` run is the first to execute them.

Showcase scenario: none; a tests-only change is exempt.

Unverified: the audible muffling itself (needs `--sound` and a listener;
headless audio is disabled), so the visual-check record is UNVERIFIED by
design. Occlusion reads the previous tick's state, and streamed runs and the
sandbox get no live occlusion (both out of scope, as before).
